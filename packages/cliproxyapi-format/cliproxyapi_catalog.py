import datetime
import time
from typing import Any

import aiohttp

CLAUDE_CATALOG_URL: str = "https://downloads.claude.ai/model-catalog/v1/catalog.json"  # what claude orders its own picker by
PICKER_CATALOG_TIMEOUT: float = 2

claude_lineup: dict[str, Any] = {}


async def read_claude_lineup() -> list[str] | None:
    if claude_lineup and time.time() < claude_lineup["expires_at"]:
        return claude_lineup["models"]

    try:
        async with (
            aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=PICKER_CATALOG_TIMEOUT), raise_for_status=True) as client,
            client.get(CLAUDE_CATALOG_URL) as answer,
        ):
            catalog: dict[str, Any] = await answer.json(content_type=None)

        selector: dict[str, Any] = catalog["surfaces"]["cc"]["model_selector_config"][0]

        models: list[str] = [model["id"] for model in selector["models"]]
        expires_at: float = datetime.datetime.fromisoformat(catalog["expires_at"]).timestamp()
    except aiohttp.ClientError, TimeoutError, LookupError, ValueError:
        return None

    claude_lineup.update(models=models, expires_at=expires_at)

    return models
