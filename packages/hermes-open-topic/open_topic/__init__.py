import asyncio
import dataclasses
import json
from collections.abc import Coroutine
from typing import Any

import gateway.run
from gateway.platforms.base import SendResult
from gateway.platforms.event import MessageEvent
from gateway.session import SessionSource
from gateway.session_context import get_session_env
from gateway.slash_commands_branch_thread import branch_dest_source, branch_thread_parent
from tools.registry import tool_error

SCHEMA: dict[str, Any] = {
    "name": "open_topic",
    "description": "Open a new topic in the current chat: the brief is posted there as its first message, and you answer it there right away. The topic is a separate conversation with its own history: it starts from the brief alone, so make the brief self-contained. Use it when a subject deserves its own thread, or when asked to open, move or continue something in a separate topic; then tell this chat about it in a line.",
    "parameters": {
        "type": "object",
        "properties": {
            "title": {
                "type": "string",
                "description": "Topic name shown in the chat's topic list, up to 128 characters",
            },
            "brief": {
                "type": "string",
                "description": "First message of the topic, answered there right away: the subject or question, and everything the conversation there needs from this one",
            },
        },
        "required": ["title", "brief"],
    },
}


# adapters keep their connections on the gateway's loop, while tools run in a worker thread
def run_on_gateway(coroutine: Coroutine[Any, Any, Any], *, runner: Any) -> Any:
    return asyncio.run_coroutine_threadsafe(coroutine, runner._gateway_loop).result()  # the adapter bounds its own requests


def open_topic(args: dict[str, Any], **kwargs: Any) -> str:
    del kwargs

    runner: Any = gateway.run._gateway_runner_ref()  # the gateway replaces this reference when it starts; a name imported at load would keep the empty default
    source: SessionSource = runner.session_store.lookup_by_session_key(get_session_env("HERMES_SESSION_KEY")).origin
    parent_id: str | None = branch_thread_parent(source)
    if parent_id is None:
        return tool_error("No topic created: no parent chat for this session")

    adapter: Any = runner._delivery_adapter_for(source)

    thread_id: str | None = run_on_gateway(adapter.create_handoff_thread(parent_id, args["title"]), runner=runner)
    if thread_id is None:
        return tool_error("No topic created: topics are off in this chat, or the bot can't manage them")

    # if the new topic is gone, fail instead of posting the brief to the main chat
    sent: SendResult = run_on_gateway(adapter.send(parent_id, args["brief"], metadata={"thread_id": thread_id, "telegram_dm_topic_created_for_send": True}), runner=runner)
    if not sent.success:
        return tool_error(f"Topic created, but the brief wasn't posted there: {sent.error}", thread_id=thread_id)

    # start the topic's conversation from the brief the way goals start their turns: a message from whoever asked here, through the usual inbound path
    topic: SessionSource = branch_dest_source(source, parent_id=parent_id, thread_id=thread_id, title=args["title"])
    topic = dataclasses.replace(topic, user_id=get_session_env("HERMES_SESSION_ACTOR_ID"), user_name=get_session_env("HERMES_SESSION_ACTOR_NAME"))  # a shared chat's stored origin is its first sender
    event: MessageEvent = runner._synthetic_prompt_event(topic, args["brief"])
    event.allow_gateway_control = False  # a brief starting with `/` stays text

    # a separate turn, so it starts from the gateway's own context like plugin injections; this turn's admission and scopes would carry over otherwise
    runner._plugin_injection_context.copy().run(run_on_gateway, adapter.handle_message(event), runner=runner)

    # supergroup topics have a link (`-100` + the id `t.me/c` takes), private chat ones don't
    if source.chat_id.startswith("-100"):
        return json.dumps({"thread_id": thread_id, "link": f"https://t.me/c/{source.chat_id.removeprefix('-100')}/{thread_id}"})

    return json.dumps({"thread_id": thread_id})


def register(ctx: Any) -> None:
    ctx.register_tool(name="open_topic", toolset="open_topic", schema=SCHEMA, handler=open_topic, default_platforms=("telegram",))
