import asyncio
import datetime
import json
import os
import re
import urllib.request
from typing import Any

from mitmproxy import http

LOGIN_CONFIG_DIR: str = os.environ["CLAUDE_CONFIG_DIR"]
GATEWAY_URL: str = os.environ["CLAUDE_CODE_GATEWAY_URL"]
GATEWAY_TOKEN_PATH: str = os.environ["CLAUDE_CODE_GATEWAY_TOKEN_PATH"]

REMOTE_CONTROL_PATH: re.Pattern[str] = re.compile(r"^/(v1/(environments|sessions|code|files)|api/oauth/files)(/|\?|$)")

remote_control_login: dict[str, Any] | None = None


def read_login_token() -> str:
    with open(f"{LOGIN_CONFIG_DIR}/.credentials.json") as file:
        return json.load(file)["claudeAiOauth"]["accessToken"]


def fetch_remote_control_login() -> dict[str, Any]:
    with open(GATEWAY_TOKEN_PATH) as file:
        request: urllib.request.Request = urllib.request.Request(f"{GATEWAY_URL}/remote-control-token", headers={"Authorization": f"Bearer {file.read()}"})

    with urllib.request.urlopen(request, timeout=10) as answer:
        return json.load(answer)


async def read_remote_control_login() -> dict[str, Any]:
    global remote_control_login

    if remote_control_login is None or datetime.datetime.fromisoformat(remote_control_login["expires_at"]) < datetime.datetime.now(datetime.UTC) + datetime.timedelta(minutes=1):
        remote_control_login = await asyncio.to_thread(fetch_remote_control_login)

    return remote_control_login


async def request(flow: http.HTTPFlow) -> None:
    # the environment secret of `work/poll` and the worker jwts look like oauth tokens but belong to the session already; swapping them gives 401
    if flow.request.headers.get("Authorization") != f"Bearer {read_login_token()}" or REMOTE_CONTROL_PATH.match(flow.request.path) is None:
        return

    # a request mitmproxy passes on unchanged would register the session under the login's account
    try:
        login: dict[str, Any] = await read_remote_control_login()
    except (OSError, ValueError) as error:
        flow.response = http.Response.make(503, f"remote control account unavailable: {error}")
        return

    flow.request.headers["Authorization"] = f"Bearer {login['access_token']}"

    if "x-organization-uuid" in flow.request.headers:
        flow.request.headers["x-organization-uuid"] = login["organization_uuid"]

    flow.metadata["swapped"] = True


def responseheaders(flow: http.HTTPFlow) -> None:
    global remote_control_login

    assert flow.response is not None  # mitmproxy calls the hook once the response headers are in

    # a revoked login answers 401; fetch the current one on the next request
    if flow.metadata.get("swapped") and flow.response.status_code == 401:
        remote_control_login = None

    # the remote control inbox is an event stream; buffered, phone messages arrive only when the server closes it (~50s)
    flow.response.stream = True
