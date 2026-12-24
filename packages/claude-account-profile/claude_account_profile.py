import json
import urllib.request
from typing import Any

PROFILE_URL: str = "https://api.anthropic.com/api/oauth/profile"


def fetch_profile(authorization: str) -> dict[str, Any]:
    request: urllib.request.Request = urllib.request.Request(PROFILE_URL, headers={"Authorization": authorization, "anthropic-beta": "oauth-2025-04-20"})

    # only claude trusts the certificate of the remote control proxy
    opener: urllib.request.OpenerDirector = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    with opener.open(request, timeout=10) as answer:
        return json.load(answer)
