import asyncio
import datetime
import json
import os
import re
import urllib.error
import urllib.request
from typing import Any

from claude_account_profile import fetch_profile
from mitmproxy import http

GATEWAY_URL: str = os.environ["CLAUDE_CODE_GATEWAY_URL"]
GATEWAY_TOKEN_PATH: str = os.environ["CLAUDE_CODE_GATEWAY_TOKEN_PATH"]

TELEMETRY_HOSTS: list[str] = [
    # keep-sorted start
    "browser-intake-us5-datadoghq.com",
    "http-intake.logs.us5.datadoghq.com",
    # keep-sorted end
]
TELEMETRY_PATH: re.Pattern[str] = re.compile(r"^/api/event_logging/")

REMOTE_CONTROL_PATH: re.Pattern[str] = re.compile(r"^/(v1/(environments|sessions|code|files)|api/oauth/files)(/|\?|$)")


# the environment secret of `work/poll` and the worker jwts look like oauth tokens but have no profile; swapping them gives 401
def has_profile(authorization: str) -> bool:
    try:
        fetch_profile(authorization)
    except urllib.error.HTTPError as error:
        if error.code in (401, 403):
            return False

        raise

    return True


def fetch_remote_control_login() -> dict[str, Any]:
    with open(GATEWAY_TOKEN_PATH) as file:
        request: urllib.request.Request = urllib.request.Request(f"{GATEWAY_URL}/remote-control-token", headers={"Authorization": f"Bearer {file.read()}"})

    with urllib.request.urlopen(request, timeout=10) as answer:
        return json.load(answer)


def is_expired(login: dict[str, Any]) -> bool:
    return datetime.datetime.fromisoformat(login["expires_at"]) < datetime.datetime.now(datetime.UTC) + datetime.timedelta(minutes=1)


class TelemetryBlock:
    def http_connect(self, flow: http.HTTPFlow) -> None:
        if flow.request.host in TELEMETRY_HOSTS:
            flow.response = http.Response.make(403)

    def request(self, flow: http.HTTPFlow) -> None:
        if TELEMETRY_PATH.match(flow.request.path) is not None:
            flow.response = http.Response.make(200, "{}", {"Content-Type": "application/json"})  # claude keeps events on disk and resends them after an error


class RemoteControlSwap:
    def __init__(self) -> None:
        self._remote_control_login: dict[str, Any] | None = None
        self._account_logins: dict[str, bool] = {}  # whether an `Authorization` header seen before is an account's

    async def request(self, flow: http.HTTPFlow) -> None:
        authorization: str | None = flow.request.headers.get("Authorization")
        if authorization is None or REMOTE_CONTROL_PATH.match(flow.request.path) is None:
            return

        # a request mitmproxy passes on unchanged would register the session under its own token's account
        try:
            if authorization not in self._account_logins:
                self._account_logins[authorization] = await asyncio.to_thread(has_profile, authorization)

            if not self._account_logins[authorization]:
                return

            login: dict[str, Any] = await self._read_remote_control_login()
        except (OSError, ValueError) as error:
            flow.response = http.Response.make(503, f"remote control account unavailable: {error}")
            return

        flow.request.headers["Authorization"] = f"Bearer {login['access_token']}"

        if "x-organization-uuid" in flow.request.headers:
            flow.request.headers["x-organization-uuid"] = login["organization_uuid"]

        flow.metadata["swapped"] = True

    def responseheaders(self, flow: http.HTTPFlow) -> None:
        assert flow.response is not None  # mitmproxy calls the hook once the response headers are in

        # a revoked login answers 401; fetch the current one on the next request
        if flow.metadata.get("swapped") and flow.response.status_code == 401:
            self._remote_control_login = None

        # the remote control inbox is an event stream; buffered, phone messages arrive only when the server closes it (~50s)
        flow.response.stream = True

    async def _read_remote_control_login(self) -> dict[str, Any]:
        if self._remote_control_login is None or is_expired(self._remote_control_login):
            login: dict[str, Any] = await asyncio.to_thread(fetch_remote_control_login)

            # cliproxyapi keeps a login it can't refresh anymore; claude would take its 401 for a problem with its own login
            if is_expired(login):
                raise ValueError(f"cliproxyapi login expired at {login['expires_at']}")

            self._remote_control_login = login

        return self._remote_control_login


addons: list[TelemetryBlock | RemoteControlSwap] = [TelemetryBlock(), RemoteControlSwap()]
