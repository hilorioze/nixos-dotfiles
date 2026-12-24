import argparse
import asyncio
import base64
import hashlib
import hmac
import json
import os
import shutil
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import uuid
from collections.abc import Callable, Collection
from datetime import date, datetime, timedelta
from pathlib import Path
from typing import Any

from atomic_file import write_file
from firebase_messaging import FcmPushClient, FcmRegisterConfig
from firebase_messaging.proto.mcs_pb2 import DataMessageStanza
from pytapo import Tapo
from pytapo.media_stream.downloader import Downloader

CLOUD_URL: str = "https://n-euw1-wap.i.tplinkcloud.com"
CLOUD_CONTEXT: ssl.SSLContext = ssl.create_default_context(cafile="@cloudCa@")  # the cloud's certificates chain to tp-link's own ca, shipped in the app

# public constants of the tapo android app
ACCESS_KEY: str = "4d11b6b9d5ea4d19a829adbb9714b057"
SIGNING_KEY: bytes = b"6ed7d97f3e73467f8a5bab90b577ba4c"
SIGNED_TIMESTAMP: str = "9999999999"  # the app signs every request with this fixed timestamp
PUSH_CONFIG: FcmRegisterConfig = FcmRegisterConfig(project_id="tapo-android", app_id="1:53827594216:android:e95bca87d0bc49bc", api_key="", messaging_sender_id="53827594216")

# the app on the phone, which the daemon passes for
CLIENT_QUERY: dict[str, str] = {
    "appName": "TP-Link_Tapo_Android",
    "appVer": "3.22.105",
    "netType": "wifi",
    "ospf": "Android 16",
    "brand": "TPLINK",
    "locale": "en_IE",
    "model": "Pixel 7a",
    "termName": "Google Pixel 7a",
    "termMeta": "1",
}
APP_VERSION_CODE: int = 7205  # the build number of `appVer`

DETECTION_TYPES: list[str] = ["Motion", "PersonDetected", "PersonEnhanced"]

HISTORY_MS: int = 12 * 3600 * 1000  # a longer window drops recent events from the reply
OVERLAP_MS: int = 3600 * 1000  # re-read the last hour so events stored out of order aren't missed
HISTORY_SECONDS: int = 60

EXPIRED_TOKEN_ERROR: int = -20651  # a token lasts about 30 days

UNREGISTERED_TOKEN_ERROR: int = -23001  # `APP_NO_SUCH_APP` in the app; the cloud keeps one push registration per account, and the app on a phone takes it on start at most once a day
REGISTRATION_SECONDS: int = 10  # how long a phone can keep the pushes after taking the registration

IDLE_SECONDS: int = 120  # keep looking for the recording of the latest detection and retrying a failed download
RESUME_MS: int = 3600 * 1000  # on start, resume saving the recordings of the cameras with a detection this recent
POLL_SECONDS: int = 5

# surveillance station's own sizes: a 160x90 thumbnail of the recording and a 320x180 preview every 20s for the timeline
THUMBNAIL_SCALE: str = "160:90"
PREVIEW_SCALE: str = "320:180"
PREVIEW_SECONDS: int = 20

CREDENTIALS_PATH: Path = Path(os.environ["CREDENTIALS_DIRECTORY"])
TERMINAL_UUID: str = (CREDENTIALS_PATH / "terminal-uuid").read_text()
ANDROID_ID: str = (CREDENTIALS_PATH / "android-id").read_text()
SECURITY_TOKEN: str = (CREDENTIALS_PATH / "security-token").read_text()
REGISTRATION_TOKEN: str = (CREDENTIALS_PATH / "registration-token").read_text()
USERNAME: str = (CREDENTIALS_PATH / "cloud-username").read_text()
PASSWORD: str = (CREDENTIALS_PATH / "cloud-password").read_text()

STATE_PATH: Path = Path(os.environ["STATE_DIRECTORY"])
DETECTIONS_PATH: Path = STATE_PATH / "detections.json"  # the time of every recent detection by its message id
LATEST_PATH: Path = STATE_PATH / "cameras.json"  # the alias and the time of the latest detection of every camera by its mac address
SAVED_PATH: Path = STATE_PATH / "saved"  # a folder per camera with a file per saved recording, named by its start time

RUNTIME_PATH: Path = Path(os.environ["RUNTIME_DIRECTORY"])
CAMERAS_METRICS_PATH: Path = RUNTIME_PATH / "tapo-cameras.prom"  # every camera of the account, for the alerts to pick the cameras out of the router's hosts
SAVING_METRICS_PATH: Path = RUNTIME_PATH / "tapo-saving.prom"  # whether the latest saving thread of every camera saved all its recordings


def post_cloud(*, path: str, parameters: dict[str, Any], query: dict[str, str]) -> dict[str, Any]:
    body: bytes = json.dumps(parameters, separators=(",", ":")).encode()
    digest: str = base64.b64encode(hashlib.md5(body).digest()).decode()

    nonce: str = str(uuid.uuid4())
    signature: str = hmac.new(SIGNING_KEY, f"{digest}\n{SIGNED_TIMESTAMP}\n{nonce}\n{path}".encode(), hashlib.sha1).hexdigest()

    request: urllib.request.Request = urllib.request.Request(
        f"{CLOUD_URL}{path}?{urllib.parse.urlencode({**CLIENT_QUERY, 'termID': TERMINAL_UUID, **query})}",
        data=body,
        headers={
            "Content-Type": "application/json;charset=UTF-8",
            "Content-MD5": digest,
            "X-Authorization": f"Timestamp={SIGNED_TIMESTAMP}, Nonce={nonce}, AccessKey={ACCESS_KEY}, Signature={signature}",
        },
    )
    with urllib.request.urlopen(request, context=CLOUD_CONTEXT, timeout=30) as response:
        return json.load(response)


class TapoCloud:
    def __init__(self) -> None:
        self._token: str = ""  # the cloud's session of this terminal

    def log_in(self) -> None:
        reply: dict[str, Any] = post_cloud(
            path="/api/v2/account/login",
            parameters={
                "appType": CLIENT_QUERY["appName"],
                "appVersion": CLIENT_QUERY["appVer"],
                "cloudUserName": USERNAME,
                "cloudPassword": PASSWORD,
                "platform": CLIENT_QUERY["ospf"],
                "refreshTokenNeeded": False,
                "terminalMeta": CLIENT_QUERY["termMeta"],
                "terminalName": CLIENT_QUERY["termName"],
                "terminalUUID": TERMINAL_UUID,
            },
            query={},
        )

        # a refused login, such as one waiting for an mfa code, carries its reason in the result, next to the account's email
        result: dict[str, Any] = reply.get("result", {})
        if "token" not in result:
            sys.exit(f"login: {reply['error_code']} {result.get('errorMsg', reply.get('msg'))}")

        self._token = result["token"]

    def fetch_cameras(self) -> dict[str, str]:
        devices: list[dict[str, Any]] = self._call(method="getDeviceList", parameters={"deviceType": "SMART.IPCAMERA"})["result"]["deviceList"]

        return {device["deviceId"]: device["deviceMac"] for device in devices}

    def register_push(self, device_ids: Collection[str]) -> None:
        self._call(
            method="postPushInfo",
            parameters={
                "mobileType": "ANDROID",
                "versionCode": APP_VERSION_CODE,
                "appPackageName": "com.tplink.iot",
                "deviceToken": REGISTRATION_TOKEN,
                "appType": CLIENT_QUERY["appName"],
                "locale": "en_US",
                "terminalUUID": TERMINAL_UUID,
                "supportNotificationMsg": True,
            },
        )
        # every event of every camera, whatever the app's notification settings say
        self._call(method="subscribeMsg", parameters={"appType": CLIENT_QUERY["appName"], "deviceToken": REGISTRATION_TOKEN, "subscribeMsgType": [f"{device_id}:all" for device_id in device_ids]})

        print(f"registered for the pushes of {len(device_ids)} cameras", flush=True)

    def holds_push_registration(self) -> bool:
        reply: dict[str, Any] = self._request(method="getSubscribeMsgType", parameters={"appType": CLIENT_QUERY["appName"], "deviceToken": REGISTRATION_TOKEN})

        return reply["error_code"] != UNREGISTERED_TOKEN_ERROR

    def fetch_detections(self, since: int) -> list[dict[str, Any]]:
        detections: list[dict[str, Any]] = []
        while True:
            page: dict[str, Any] = self._call(
                method="getAppNotificationByPage",
                parameters={
                    "appType": CLIENT_QUERY["appName"],
                    "mobileType": "ANDROID",
                    "terminalUUID": TERMINAL_UUID,
                    "deviceToken": "",
                    "locale": "en_US",
                    "direction": "asc",
                    "index": len(detections),
                    "indexTime": since,
                    "limit": 50,
                    "contentVersion": 3,
                    "msgTypes": DETECTION_TYPES,
                },
            )["result"]
            detections += page["notifications"]

            if not page["hasNextPage"]:
                return detections

    def _request(self, *, method: str, parameters: dict[str, Any]) -> dict[str, Any]:
        reply: dict[str, Any] = post_cloud(path=f"/api/v2/common/{method}", parameters=parameters, query={"token": self._token})

        if reply["error_code"] != EXPIRED_TOKEN_ERROR:
            return reply

        self.log_in()

        return post_cloud(path=f"/api/v2/common/{method}", parameters=parameters, query={"token": self._token})

    def _call(self, *, method: str, parameters: dict[str, Any]) -> dict[str, Any]:
        reply: dict[str, Any] = self._request(method=method, parameters=parameters)

        # the cloud answers errors such as an expired token with http 200
        if reply["error_code"] != 0:
            sys.exit(f"{method}: {reply}")

        return reply


def format_mac(mac: str) -> str:
    # the notation of the router's hosts metrics, which the alerts join on
    return ":".join(mac[index : index + 2] for index in range(0, len(mac), 2)).lower()


def read_gateway() -> str:
    routes: list[list[str]] = [route.split() for route in Path("/proc/net/route").read_text().splitlines()[1:]]  # [1:] skips header row
    gateway: str = next(route[2] for route in routes if route[1] == "00000000")

    return socket.inet_ntoa(struct.pack("<I", int(gateway, 16)))  # the kernel prints the address as a little-endian hex number


def find_camera_host(mac: str) -> str:
    # the router serves a self-signed certificate
    context: ssl.SSLContext = ssl._create_unverified_context()
    with urllib.request.urlopen(f"https://{read_gateway()}/api/v1/hosts", context=context, timeout=30) as response:
        hosts: list[dict[str, Any]] = json.load(response)[0]["hosts"]["list"]

    return next(host["ipaddress"] for host in hosts if host["macaddress"].replace(":", "").upper() == mac)


def list_recordings(tapo: Tapo, day: date) -> list[dict[str, Any]]:
    return [next(iter(entry.values())) for entry in tapo.getRecordings(f"{day:%Y%m%d}")]


def download_recording(tapo: Tapo, *, recording: dict[str, Any], clip_path: Path) -> tuple[str, float]:
    downloader: Downloader = Downloader(tapo, recording["startTime"], recording["endTime"], tapo.getTimeCorrection(), f"{clip_path.parent}/", fileName=clip_path.name)
    statuses: list[dict[str, Any] | str] = []  # the downloader reports its progress as dicts between the start and finish messages
    status: dict[str, Any] = asyncio.run(downloader.downloadFile(callbackFunc=statuses.append))

    # the progress is the length of the video the camera has sent so far
    downloaded_seconds: float = max((progress["progress"] for progress in statuses if isinstance(progress, dict)), default=0)

    return status["currentAction"], downloaded_seconds


def grab_frame(clip_path: Path, *, offset: int, scale: str) -> bytes:
    return subprocess.run(["ffmpeg", "-loglevel", "error", "-ss", str(offset), "-i", clip_path, "-frames:v", "1", "-vf", f"scale={scale}", "-f", "mjpeg", "-"], capture_output=True, check=True).stdout


def import_clip(clip_path: Path, *, recording: dict[str, Any], camera_path: Path) -> None:
    started_at: datetime = datetime.fromtimestamp(recording["startTime"])
    folder: str = f"{started_at:%Y%m%d%p}"

    # build the camera folder's layout aside, hidden from the import, then move it in with the clip last
    with tempfile.TemporaryDirectory(prefix=".", dir=camera_path) as temporary:
        layout_path: Path = Path(temporary)

        thumbnail_path: Path = layout_path / "@SSRECMETA" / "Thumbnail" / folder / str(recording["startTime"])
        thumbnail_path.parent.mkdir(parents=True)
        thumbnail_path.write_bytes(base64.b64encode(grab_frame(clip_path, offset=0, scale=THUMBNAIL_SCALE)))

        previews_path: Path = layout_path / "@SSRECMETA" / "Preview" / folder / str(recording["startTime"])
        previews_path.mkdir(parents=True)
        preview: bytes = grab_frame(clip_path, offset=0, scale=PREVIEW_SCALE)
        for preview_time in range(recording["startTime"] // PREVIEW_SECONDS * PREVIEW_SECONDS, recording["endTime"], PREVIEW_SECONDS):
            if preview_time > recording["startTime"]:
                # the camera can report an end time past the last frame; reuse the previous preview
                try:
                    preview = grab_frame(clip_path, offset=preview_time - recording["startTime"], scale=PREVIEW_SCALE)
                except subprocess.CalledProcessError as error:
                    print(f"reusing the previous preview for {camera_path.name} at {preview_time}: {error}", flush=True)

            (previews_path / str(preview_time)).write_bytes(preview)

        # the layout of surveillance station's own recording names; reindex takes the start time from it
        recording_path: Path = layout_path / folder / f"{camera_path.name}-{started_at:%Y%m%d-%H%M%S}-{recording['startTime']}000-7.mp4"
        recording_path.parent.mkdir()
        shutil.move(clip_path, recording_path)

        for path in sorted([path for path in layout_path.rglob("*") if path.is_file()], key=lambda path: path.suffix == ".mp4"):
            destination_path: Path = camera_path / path.relative_to(layout_path)
            destination_path.parent.mkdir(parents=True, exist_ok=True)
            path.rename(destination_path)


class RecordingSaver:
    def __init__(self, *, import_path: Path, skipped_cameras: Collection[str]) -> None:
        self._import_path: Path = import_path  # a folder per camera named by its mac address, holding its alias and its recordings for surveillance station
        self._skipped_cameras: Collection[str] = skipped_cameras  # the mac addresses of the cameras whose recordings stay on their sd cards

        # by the camera's mac address
        self._latest: dict[str, dict[str, Any]] = json.loads(LATEST_PATH.read_text()) if LATEST_PATH.exists() else {}  # its alias and the time of its latest detection
        self._last_detected_at: dict[str, float] = {}  # when a new detection or a restart last asked its thread to keep going
        self._threads: dict[str, threading.Thread] = {}  # the thread saving its recordings
        self._failed: dict[str, bool] = {}  # whether its latest thread left a recording unsaved

        self._threads_lock: threading.Lock = threading.Lock()  # a detection either reaches a running thread or starts a new one, never one that is quitting
        self._failed_lock: threading.Lock = threading.Lock()  # threads of several cameras rewrite the same metrics file

    def save_detection(self, mac: str, *, alias: str, detected_at: int) -> None:
        # the history can bring a detection older than one already pushed
        latest_detected_at: int = self._latest.get(mac, {}).get("detectedAt", 0)
        self._latest[mac] = {"alias": alias, "detectedAt": max(detected_at, latest_detected_at)}
        write_file(LATEST_PATH, text=json.dumps(self._latest))

        self._start(mac)

    # a restart cuts off saving the recordings of the latest detections
    def resume(self) -> None:
        for mac, detection in self._latest.items():
            if time.time() * 1000 - detection["detectedAt"] < RESUME_MS:
                self._start(mac)

    # save the camera's recordings from its sd card once it detects something, without waking a battery camera up otherwise; an unreachable camera fails only its thread, and its next detection starts another
    def _start(self, mac: str) -> None:
        if mac in self._skipped_cameras:
            return

        with self._threads_lock:
            self._last_detected_at[mac] = time.time()

            if mac not in self._threads or not self._threads[mac].is_alive():
                self._threads[mac] = threading.Thread(target=self._run, args=(mac,), daemon=True)  # a daemon, so that a failed cloud request still ends the process
                self._threads[mac].start()

    def _run(self, mac: str) -> None:
        saved: bool = False

        try:
            saved = self._save_recordings(mac)
        finally:
            self._export_failed(mac, failed=not saved)  # an unreachable camera or a missing sd card ends the thread with an exception

    def _save_recordings(self, mac: str) -> bool:
        camera_path: Path = self._import_path / mac
        saved_path: Path = SAVED_PATH / mac

        camera_path.mkdir(exist_ok=True)
        saved_path.mkdir(parents=True, exist_ok=True)

        write_file(camera_path / ".alias", text=self._latest[mac]["alias"])  # names the camera surveillance station adds for the folder

        tapo: Tapo = Tapo(find_camera_host(mac), "admin", PASSWORD, PASSWORD)  # the camera's local admin takes the cloud account's password
        tapo.getUserID()  # the downloader reads it inside its event loop, where pytapo can't request it; cache it first

        idle_since: float = time.time()
        while True:
            listed_at: float = time.time()
            detected_at: int = self._latest[mac]["detectedAt"] // 1000  # the recordings' times are in seconds
            recorded: bool = False  # the camera lists a recording of the latest detection
            failed: bool = False
            fresh_until: float = 0  # when the downloader takes the newest unsaved recording

            # the camera downloads only from the day it listed last, so save each day's recordings right after listing them
            for day in [date.today() - timedelta(days=1), date.today()]:
                recordings: list[dict[str, Any]] = list_recordings(tapo, day)
                recorded |= any(recording["endTime"] >= detected_at for recording in recordings)

                pending: list[dict[str, Any]] = [recording for recording in recordings if not (saved_path / str(recording["startTime"])).exists()]
                for recording in pending:
                    # the downloader refuses a recording changed within its fresh time, which the camera may still be writing
                    recording_fresh_until: float = recording["endTime"] + tapo.getTimeCorrection() + Downloader.FRESH_RECORDING_TIME_SECONDS
                    if recording_fresh_until > time.time():
                        fresh_until = max(fresh_until, recording_fresh_until)
                    elif self._save_recording(tapo, mac=mac, recording=recording):
                        idle_since = time.time()
                    else:
                        failed = True

            # a battery camera stays awake while anything talks to it; come back once the recordings are done instead of polling it
            if fresh_until:
                time.sleep(max(fresh_until - time.time(), 0))

                continue

            if (failed or not recorded) and time.time() - max(idle_since, self._last_detected_at[mac]) < IDLE_SECONDS:
                time.sleep(POLL_SECONDS)

                continue

            # a detection during the listing may have a recording the listing missed
            with self._threads_lock:
                if self._last_detected_at[mac] < listed_at:
                    del self._threads[mac]

                    return not failed

    def _save_recording(self, tapo: Tapo, *, mac: str, recording: dict[str, Any]) -> bool:
        alias: str = self._latest[mac]["alias"]
        started_at: datetime = datetime.fromtimestamp(recording["startTime"])

        with tempfile.TemporaryDirectory() as temporary:
            clip_path: Path = Path(temporary) / "recording.mp4"
            action: str
            downloaded_seconds: float
            action, downloaded_seconds = download_recording(tapo, recording=recording, clip_path=clip_path)

            # the sd card can hold less video than the camera lists for a recording, and the downloader drops a clip that falls short; save the part the camera sends
            if action == "Giving up" and downloaded_seconds > 0:
                recording = {**recording, "endTime": recording["startTime"] + int(downloaded_seconds) - 1}
                action, downloaded_seconds = download_recording(tapo, recording=recording, clip_path=clip_path)

            # the downloader leaves no file when it gives up or finds the camera busy
            if not clip_path.exists():
                print(f"no clip for the {alias} recording at {started_at} ({action}), retrying on the next poll", flush=True)  # journald gets a pipe, which python buffers until the run ends

                return False

            import_clip(clip_path, recording=recording, camera_path=self._import_path / mac)

        (SAVED_PATH / mac / str(recording["startTime"])).touch()
        print(f"saved the {alias} recording at {started_at}", flush=True)

        return True

    def _export_failed(self, mac: str, *, failed: bool) -> None:
        with self._failed_lock:
            self._failed[mac] = failed

            write_file(SAVING_METRICS_PATH, text="".join(f'tapo_camera_saving_failed{{mac="{format_mac(camera)}",alias="{self._latest[camera]["alias"]}"}} {int(camera_failed)}\n' for camera, camera_failed in self._failed.items()))


# the tapo app's pushes are plain data messages, while the library handles only encrypted web pushes
class DetectionPushClient(FcmPushClient):
    def __init__(self, report_detection: Callable[..., None]) -> None:
        super().__init__(lambda *_: None, PUSH_CONFIG, {"gcm": {"android_id": ANDROID_ID, "security_token": SECURITY_TOKEN, "app_id": "com.tplink.iot"}})

        self._report_detection: Callable[..., None] = report_detection

    def _handle_data_message(self, msg: DataMessageStanza) -> None:
        push: dict[str, str] = {entry.key: entry.value for entry in msg.app_data}

        if push.get("msgType") in DETECTION_TYPES:
            self._report_detection(message_id=push["msgId"], camera=push, title=push["title"])


class DetectionWatcher:
    def __init__(self, *, cloud: TapoCloud, saver: RecordingSaver) -> None:
        self._cloud: TapoCloud = cloud
        self._saver: RecordingSaver = saver

        self._cameras: dict[str, str] = {}  # the mac address of every camera by its device id
        self._seen: dict[str, int] = json.loads(DETECTIONS_PATH.read_text()) if DETECTIONS_PATH.exists() else {}

    async def watch(self) -> None:
        await asyncio.to_thread(self._cloud.log_in)
        await self._register_cameras(await asyncio.to_thread(self._cloud.fetch_cameras))

        client: DetectionPushClient = DetectionPushClient(self._report_detection)
        await client.start()

        self._saver.resume()

        history_read_at: float = 0
        while True:
            # the history catches the detections whose pushes went to a phone while it held the registration
            registered: bool = await asyncio.to_thread(self._cloud.holds_push_registration)
            if not registered:
                await asyncio.to_thread(self._cloud.register_push, self._cameras)

            if not registered or time.monotonic() - history_read_at >= HISTORY_SECONDS:
                # a camera added in the app gets no pushes until it is subscribed
                cameras: dict[str, str] = await asyncio.to_thread(self._cloud.fetch_cameras)
                if cameras != self._cameras:
                    await self._register_cameras(cameras)

                await self._read_history()
                history_read_at = time.monotonic()

            await asyncio.sleep(REGISTRATION_SECONDS)

    async def _register_cameras(self, cameras: dict[str, str]) -> None:
        self._cameras = cameras
        write_file(CAMERAS_METRICS_PATH, text="".join(f'tapo_camera{{mac="{format_mac(mac)}"}} 1\n' for mac in cameras.values()))

        await asyncio.to_thread(self._cloud.register_push, cameras)

    async def _read_history(self) -> None:
        since: int = max(max(self._seen.values(), default=0) - OVERLAP_MS, int(time.time() * 1000) - HISTORY_MS)
        detections: list[dict[str, Any]] = await asyncio.to_thread(self._cloud.fetch_detections, since)

        for detection in detections:
            self._report_detection(message_id=detection["msgId"], camera=detection["attachments"], title=detection["title"])

        newest: int = max(self._seen.values(), default=0)
        self._seen = {message_id: detected_at for message_id, detected_at in self._seen.items() if detected_at >= newest - OVERLAP_MS}

        write_file(DETECTIONS_PATH, text=json.dumps(self._seen))

    def _report_detection(self, *, message_id: str, camera: dict[str, Any], title: str) -> None:
        # the history keeps the detections of a camera removed from the account
        if message_id in self._seen or camera["deviceId"] not in self._cameras:
            return

        detected_at: int = int(camera["msgTime"])

        self._seen[message_id] = detected_at
        print(f"{camera['alias']} ({camera['deviceModel']}): {title} at {datetime.fromtimestamp(detected_at / 1000):%Y-%m-%d %H:%M:%S}", flush=True)

        self._saver.save_detection(self._cameras[camera["deviceId"]], alias=camera["alias"], detected_at=detected_at)

        write_file(DETECTIONS_PATH, text=json.dumps(self._seen))


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()
    parser.add_argument("--import-path", type=Path, required=True)
    parser.add_argument("--skip-camera", metavar="MAC", action="append", default=[])

    return parser.parse_args()


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    saver: RecordingSaver = RecordingSaver(import_path=arguments.import_path, skipped_cameras=arguments.skip_camera)
    watcher: DetectionWatcher = DetectionWatcher(cloud=TapoCloud(), saver=saver)

    asyncio.run(watcher.watch())


if __name__ == "__main__":
    main()
