import json
import os
from dataclasses import fields
from datetime import UTC, datetime
from pathlib import Path
from typing import TYPE_CHECKING, Any

import httpx
from cliproxyapi_catalog import read_claude_lineup
from cliproxyapi_format import describe_quota, label_model, split_provider, uncloak_model
from providers import bundled_profile, register_provider
from providers.base import ProviderProfile

# hermes loads provider plugins while it imports these, so the hooks import them when they run
if TYPE_CHECKING:
    from agent.account_usage import AccountUsageSnapshot, AccountUsageWindow

QUOTAS_URL: str = os.environ["CLIPROXYAPI_QUOTAS_URL"]
QUOTAS_TIMEOUT: float = 5  # hermes gives up on a usage hook after 10s
FOOTER_TIMEOUT: float = 1  # hermes stops waiting for the footer's fields after 1s

CODEX_PRIORITIES: dict[str, int] = json.loads(Path(__file__).with_name("codex-priorities.json").read_text())

custom: ProviderProfile | None = bundled_profile("custom")
if custom is None:
    raise RuntimeError("Hermes has no bundled custom provider")


def read_quotas(*, api_key: str, timeout: float) -> dict[str, list[dict[str, Any]]]:
    response: httpx.Response = httpx.get(f"{QUOTAS_URL}/quotas", params={"timeout": timeout}, headers={"Authorization": f"Bearer {api_key}"}, timeout=timeout + 0.5)
    response.raise_for_status()

    return response.json()


def build_window(*, provider: str, account: dict[str, Any], pool: dict[str, Any], window: dict[str, Any]) -> AccountUsageWindow:
    from agent.account_usage import AccountUsageWindow

    label: str = " ".join(filter(None, [provider, account["label"], account["variant"], pool["name"], window["label"]]))
    reset_at: datetime | None = datetime.fromtimestamp(window["resets_at"], UTC) if window["resets_at"] else None  # an unstarted window has no reset yet

    return AccountUsageWindow(label=label, used_percent=100 - window["remaining"], reset_at=reset_at, scope="model")  # a spent account leaves the others serving


class CLIProxyAPIProfile(type(custom)):
    @staticmethod
    def served_account_from_headers(headers: httpx.Headers) -> str | None:
        match headers.get("X-CPA-TRACE-ID", "").split("-", 2):
            case [_, index, _]:
                return index

        return None

    @staticmethod
    def order_picker_models(models: list[str]) -> list[str]:
        from tools.context import run_async

        lineup: list[str] = run_async(read_claude_lineup()) or []
        claude: dict[str, int] = {model: index for index, model in enumerate(lineup)}

        def rank(model_id: str) -> tuple[int, str, float, str]:
            provider, model = split_provider(uncloak_model(model_id))
            if provider == "claude":
                # keep models outside claude's selector reachable on the last pages
                return 2 if claude and model not in claude else 0, provider, claude.get(model, 0), model_id

            priority: float = CODEX_PRIORITIES.get(model, float("inf")) if provider == "codex" else 0

            return 1, provider, priority, model_id

        return sorted(models, key=rank)

    def format_model(self, *, model: str) -> str:
        from hermes_cli.runtime_provider import resolve_runtime_provider

        runtime: dict[str, Any] = resolve_runtime_provider(requested=self.name)

        # the anthropic listing names every model, falling back to its id
        response: httpx.Response = httpx.get(f"{runtime['base_url']}/models", headers={"Authorization": f"Bearer {runtime['api_key']}", "Anthropic-Version": "2023-06-01"}, timeout=FOOTER_TIMEOUT)
        response.raise_for_status()

        display_name: str = next(entry["display_name"] for entry in response.json()["data"] if uncloak_model(entry["id"]) == model)

        provider, _ = split_provider(model)

        return label_model(provider=provider, display_name=display_name)

    def format_account_quota(self, account: str) -> str:
        from hermes_cli.runtime_provider import resolve_runtime_provider

        runtime: dict[str, Any] = resolve_runtime_provider(requested=self.name)
        quotas: dict[str, list[dict[str, Any]]] = read_quotas(api_key=runtime["api_key"], timeout=0)  # use the last response headers without waiting for other accounts to refresh

        served: list[dict[str, Any]] = [login for accounts in quotas.values() for login in accounts if login["auth_index"] == account]

        return describe_quota(accounts=served)

    def fetch_account_usage(self, *, base_url: str | None = None, api_key: str | None = None) -> AccountUsageSnapshot:
        from agent.account_usage import AccountUsageSnapshot
        from hermes_cli.runtime_provider import resolve_runtime_provider

        runtime: dict[str, Any] = resolve_runtime_provider(requested=self.name, explicit_base_url=base_url, explicit_api_key=api_key)
        quotas: dict[str, list[dict[str, Any]]] = read_quotas(api_key=runtime["api_key"], timeout=QUOTAS_TIMEOUT)

        windows: list[AccountUsageWindow] = []
        details: list[str] = []
        for provider, accounts in quotas.items():
            windows.extend(build_window(provider=provider, account=account, pool=pool, window=window) for account in accounts for pool in account["pools"] for window in pool["windows"])

            if details:
                details.append("")

            details.append(provider.capitalize())
            details.extend(describe_quota(accounts=accounts).splitlines())

        return AccountUsageSnapshot(provider=self.name, source="cliproxyapi", fetched_at=datetime.now(UTC), title="Subscription limits · remaining", windows=tuple(windows), details=tuple(details), details_only=True)


register_provider(CLIProxyAPIProfile(**{field.name: getattr(custom, field.name) for field in fields(custom) if field.init}))
