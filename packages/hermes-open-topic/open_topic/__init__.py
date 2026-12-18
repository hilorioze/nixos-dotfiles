import asyncio
import json
from typing import Any

from gateway.platforms.base import SendResult
from gateway.session import SessionEntry, SessionSource
from gateway.session_context import bound_session_env, bound_session_key
from gateway.session_identity import replace_source
from gateway.slash_commands_session import _branch_message
from persistence.conversation.messages import ConversationMessage, NewMessage
from persistence.conversation.sessions import MAX_TITLE_LENGTH, NewSession, SessionLineageKind, SessionRecord, TitleConflict
from persistence.core.errors import PersistenceError
from persistence.core.identity import SessionId
from session_rules.session_ids import new_session_id
from session_rules.turns import repair_message_sequence
from tools.registry import tool_error

SCHEMA: dict[str, Any] = {
    "name": "open_topic",
    "description": "Branch the conversation into a new topic in this chat. The topic inherits the history up to this tool call. Write your first reply there in message, then point this chat to the topic. Call separately after any tools whose results the topic needs.",
    "parameters": {
        "type": "object",
        "properties": {
            "title": {"type": "string", "description": "Topic name", "minLength": 1, "maxLength": 128},
            "message": {"type": "string", "description": "Your answer or next question in the new topic", "minLength": 1},
        },
        "required": ["title", "message"],
    },
}


def branch_history(rows: tuple[ConversationMessage, ...]) -> list[NewMessage]:
    history: list[dict[str, Any]] = [row.as_openai_message() for row in rows]

    # hermes saves the entire batch before executing any of its calls; its results belong to the parent
    answered: set[str] = set()
    while history and history[-1]["role"] == "tool":
        answered.add(history.pop()["tool_call_id"])

    # deferred tools share the name `tool_call` in the transcript
    if not history or not any(call["id"] not in answered for call in history[-1].get("tool_calls") or []):
        return []

    history.pop()
    repair_message_sequence(None, history)

    return [_branch_message(row) for row in history]


async def branch_topic(*, runner: Any, title: str, message: str) -> str:
    sessions: Any = runner.async_session_store
    entry: SessionEntry | None = await sessions.lookup_by_session_key(bound_session_key())
    if entry is None or entry.origin is None or entry.session_id != bound_session_env("HERMES_SESSION_ID"):
        return tool_error("No topic created: the calling session is no longer active")

    store: Any = runner.persistence.aio

    # `load_transcript` repairs away calls without results, including the one opening this topic
    history: list[NewMessage] = branch_history(await store.messages.read_conversation(entry.session_id))
    if not history:
        return tool_error("No topic created: could not locate the current tool call in the conversation")

    # a shared chat's stored origin is its first sender
    source: SessionSource = replace_source(entry.origin, user_id=bound_session_env("HERMES_SESSION_ACTOR_ID"), user_name=bound_session_env("HERMES_SESSION_ACTOR_NAME"))
    topic: SessionSource | None = await runner._branch_open_thread(source, title)
    if topic is None:
        return tool_error("No topic created: topics are off in this chat, or the bot can't manage them")

    key: str = runner._session_key_for_source(topic)
    if key == entry.session_key or await sessions.lookup_by_session_key(key) is not None:
        return tool_error("Topic created, but its route is already in use", thread_id=topic.thread_id)

    destination: SessionEntry = await sessions.get_or_create_session(topic)
    parent: SessionRecord = await store.sessions.get(entry.session_id)
    child: SessionId = SessionId(new_session_id())
    branch: NewSession = NewSession(
        session_id=child,
        source=source.platform.value,
        model=parent.model,
        parent_session_id=parent.session_id,
        lineage_kind=SessionLineageKind.BRANCH,
        session_key=key,
        chat_id=topic.chat_id,
        chat_type=topic.chat_type,
        thread_id=topic.thread_id,
        user_id=topic.user_id,
        origin=topic.to_dict(),
        display_name=entry.display_name,
        system_prompt=parent.system_prompt,
    )
    try:
        await store.sessions.create(branch)
        await store.messages.append_batch(child, history)
    except PersistenceError as error:
        return tool_error(f"Topic created, but its history could not be copied: {error}", thread_id=topic.thread_id)

    try:
        await store.sessions.set_title(child, title[:MAX_TITLE_LENGTH])
    except TitleConflict:
        pass  # telegram allows duplicate titles, hermes doesn't

    if runner._is_session_running(key) or await store.messages.latest_conversation_role(destination.session_id) is not None:
        return tool_error("Topic created, but a conversation already started there", thread_id=topic.thread_id)

    with runner._telegram_topic_publication(topic):
        if not await sessions.switch_session(key, child, expected_session_id=destination.session_id):
            return tool_error("Topic created, but its session changed before the branch was ready", thread_id=topic.thread_id)

    runner._clear_session_boundary_security_state(key)
    runner._evict_cached_agent(key)

    # the stored override excludes credentials and one-turn model choices
    await sessions.set_model_override(key, entry.model_override)
    runner._set_session_reasoning_override(key, runner._session_state(entry.session_key).conversation.reasoning_override)

    adapter: Any = runner._delivery_adapter_for(topic)
    sent: SendResult = await adapter.send(topic.chat_id, message, metadata={"thread_id": topic.thread_id, "telegram_dm_topic_created_for_send": True})  # a deleted topic must not redirect the reply to the main chat
    if not sent.success:
        return tool_error(f"Topic created, but the reply wasn't posted there: {sent.error}", thread_id=topic.thread_id)

    try:
        await store.messages.append(child, NewMessage(role="assistant", content=message, platform_message_id=sent.message_id))
    except PersistenceError as error:
        return tool_error(f"Reply posted in the new topic, but not saved to its history: {error}", thread_id=topic.thread_id)

    # supergroup topics have a link (`-100` + the id `t.me/c` takes), private chat ones don't
    if topic.chat_id.startswith("-100"):
        return json.dumps({"thread_id": topic.thread_id, "link": f"https://t.me/c/{topic.chat_id.removeprefix('-100')}/{topic.thread_id}"})

    return json.dumps({"thread_id": topic.thread_id})


def open_topic(args: dict[str, Any], **kwargs: Any) -> str:
    del kwargs

    import gateway.run  # hermes loads plugins while importing this module; at the top of the file both imports wait for each other

    runner: Any = gateway.run._gateway_runner_ref()
    title: str = args["title"].strip()
    message: str = args["message"].strip()
    if not title or not message:
        return tool_error("Provide a topic name and a first reply")

    # adapters keep their connections on the gateway's loop, while tools run in a worker thread
    return asyncio.run_coroutine_threadsafe(branch_topic(runner=runner, title=title, message=message), runner._gateway_loop).result()


def register(ctx: Any) -> None:
    ctx.register_tool(name="open_topic", toolset="open_topic", schema=SCHEMA, handler=open_topic, default_platforms=("telegram",))
