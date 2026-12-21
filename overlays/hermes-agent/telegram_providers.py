import asyncio
import json
import re
import sqlite3
import time
from dataclasses import dataclass
from typing import Any, ClassVar

from gateway.byok import add_provider, count_models, database, provider_row, provider_rows, remove_provider, replace_key, toggle_provider
from hermes_cli.models import clear_provider_models_cache
from plugins.platforms.telegram.callback_answer import answer_callback
from telegram import Bot, ForceReply, InlineKeyboardButton, InlineKeyboardMarkup, Message, Update
from telegram.error import TelegramError
from telegram.ext import ApplicationHandlerStop, ContextTypes
from telegram.ext.filters import MessageFilter
from yarl import URL

KEY_PATTERN: re.Pattern[str] = re.compile(r"(?=.*\d)[\w.-]{16,}", re.ASCII)


@dataclass(frozen=True, slots=True, kw_only=True)
class KeyRequest:
    menu: Message
    prompt_id: int

    slug: str  # empty for a new provider

    expires_at: float


Screen = tuple[str, InlineKeyboardMarkup]


def button(label: str, *data: str) -> InlineKeyboardButton:
    return InlineKeyboardButton(label, callback_data=":".join(("pv", *data)))


def list_screen() -> Screen:
    rows: list[sqlite3.Row] = provider_rows()
    keyboard: list[list[InlineKeyboardButton]] = [[button(row["name"] if row["enabled"] else f"{row['name']} (off)", "open", row["slug"])] for row in rows]
    text: str = "Tap a provider to change it." if rows else "Connect any OpenAI-compatible API with your own key."

    return f"🔌 Providers\n\n{text}\nTheir models show up in /model.", InlineKeyboardMarkup([*keyboard, [button("+ Add provider", "add")], [button("✗ Close", "close")]])


def provider_screen(row: sqlite3.Row, *, status: str) -> Screen:
    slug: str = row["slug"]
    keyboard: list[list[InlineKeyboardButton]] = [
        [button("✓ Free models only" if row["free_only"] else "Free models only", "free", slug)],
        [button("Replace key", "key", slug), button("Turn off" if row["enabled"] else "Turn on", "toggle", slug)],
        [button("Remove", "remove", slug), button("‹ Back", "list")],
    ]

    return f"🔌 {row['name']}\n{row['endpoint']}\n\n{status}", InlineKeyboardMarkup(keyboard)


class ProvidersMenu(MessageFilter):
    _REQUEST_LIFETIME: ClassVar[int] = 600

    def __init__(self, adapter: Any, bot: Bot) -> None:
        super().__init__()

        self._adapter: Any = adapter
        self._requests: dict[tuple[int, int], KeyRequest] = {}

        for row in self._open_requests():
            menu: Message = Message.de_json(json.loads(row["menu"]), bot)
            self._watch(KeyRequest(menu=menu, prompt_id=row["prompt_id"], slug=row["slug"], expires_at=row["expires_at"]), user_id=row["user_id"])

    @staticmethod
    def _open_requests() -> list[sqlite3.Row]:
        with database() as db:
            return db.execute("SELECT * FROM key_requests").fetchall()

    # matches the message answering a key request, which must never reach the model
    def filter(self, message: Message) -> bool:
        if message.from_user is None:
            return False

        request: KeyRequest | None = self._requests.get((message.chat_id, message.from_user.id))
        if request is None:
            return False

        # a late key must not reach the model either; the rest of the chat goes on
        if message.date.timestamp() > request.expires_at:
            return any(KEY_PATTERN.fullmatch(word) for word in str(message.text).split())

        replied: Message | None = message.reply_to_message

        return message.chat.type == "private" or (replied is not None and replied.message_id == request.prompt_id)

    async def tap(self, update: Update, _context: ContextTypes.DEFAULT_TYPE) -> None:
        self._adapter._accept_update()
        query: Any = self._adapter._dm_prompt_index.track(update.callback_query, self._adapter._bot)
        if query.message is None:
            await answer_callback(query, "Open /providers again.")
            return
        if not await self._adapter._callback_authorized(query, self._adapter._callback_ctx(query), "You can't use this bot."):
            return

        menu: Message = query.message
        user_id: int = query.from_user.id
        action, slug = [*query.data.split(":"), ""][1:3]
        await answer_callback(query)
        await self._cancel(chat_id=menu.chat_id, user_id=user_id)

        if action == "close":
            await menu.delete()
            return
        if action == "list":
            await self._render(menu, screen=list_screen())
            return
        if action == "add":
            await self._ask(menu, user=query.from_user, slug="", text="Reply with the API URL and key in one message:\n\nhttps://api.example.com/v1 sk-…")
            return

        row: sqlite3.Row | None = provider_row(slug)
        if row is None:
            await self._render(menu, screen=list_screen())
            return

        if action == "key":
            await self._ask(menu, user=query.from_user, slug=slug, text=f"Reply with the new key for {row['name']}.")
        elif action == "remove":
            confirmation: InlineKeyboardMarkup = InlineKeyboardMarkup([[button("Remove", "drop", slug), button("‹ Back", "open", slug)]])
            await self._render(menu, screen=(f"Remove {row['name']} and its key?", confirmation))
        elif action == "drop":
            remove_provider(slug)
            await self._render(menu, screen=list_screen())
        else:
            if action in {"toggle", "free"}:
                toggle_provider(slug, column="enabled" if action == "toggle" else "free_only")
            await self._open(menu, slug=slug)

    async def receive(self, update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
        self._adapter._accept_update()
        message: Any = update.message
        request: KeyRequest = self._requests[(message.chat_id, message.from_user.id)]
        words: list[str] = str(message.text).split()
        deleted: bool = await self._adapter.delete_message_confirmed(str(message.chat_id), str(message.message_id))
        await self._cancel(chat_id=message.chat_id, user_id=message.from_user.id)
        if not deleted:
            await message.reply_text("I can't delete messages here, so delete this one yourself: it has your key.")

        context.application.create_task(self._connect(request, words=words))

        raise ApplicationHandlerStop

    async def _connect(self, request: KeyRequest, *, words: list[str]) -> None:
        retry: InlineKeyboardButton = button("Try again", "key", request.slug) if request.slug else button("Try again", "add")
        back: InlineKeyboardButton = button("‹ Back", "open", request.slug) if request.slug else button("‹ Back", "list")
        keyboard: InlineKeyboardMarkup = InlineKeyboardMarkup([[retry, back]])
        await self._render(request.menu, screen=("Checking the key…", InlineKeyboardMarkup([[back]])))

        try:
            slug: str = await self._save(words, slug=request.slug)
        except ValueError as error:
            await self._render(request.menu, screen=(str(error), keyboard))
        else:
            await self._open(request.menu, slug=slug)

    @staticmethod
    async def _save(words: list[str], *, slug: str) -> str:
        if slug:
            if len(words) != 1:
                raise ValueError("Send only the key.")
            await replace_key(slug, key=words[0])

            return slug

        if len(words) != 2:
            raise ValueError("Send the URL and the key separated by a space.")

        return await add_provider(words[0], key=words[1])

    async def _ask(self, menu: Message, *, user: Any, slug: str, text: str) -> None:
        group: bool = menu.chat.type != "private"
        await self._render(menu, screen=("Waiting for your reply. I'll delete it right after reading.", InlineKeyboardMarkup([[button("‹ Back", "open", slug) if slug else button("‹ Back", "list")]])))
        # `selective` opens the reply field only for the mentioned person
        prompt: Message = await menu.reply_text(f"{user.mention_html()}\n{text}" if group else text, parse_mode="HTML", reply_markup=ForceReply(selective=group), do_quote=False, disable_web_page_preview=True)
        request: KeyRequest = KeyRequest(menu=menu, prompt_id=prompt.message_id, slug=slug, expires_at=time.time() + self._REQUEST_LIFETIME)
        with database() as db:
            db.execute("REPLACE INTO key_requests VALUES (?, ?, ?, ?, ?, ?)", (menu.chat_id, user.id, menu.to_json(), request.prompt_id, slug, request.expires_at))
        self._watch(request, user_id=user.id)

    def _watch(self, request: KeyRequest, *, user_id: int) -> None:
        self._requests[(request.menu.chat_id, user_id)] = request
        delay: float = max(request.expires_at - time.time(), 60)  # after a restart the bot has to connect first
        asyncio.get_running_loop().call_later(delay, lambda: asyncio.ensure_future(self._expire(request, user_id=user_id)))

    async def _expire(self, request: KeyRequest, *, user_id: int) -> None:
        chat_id: int = request.menu.chat_id
        if self._requests.get((chat_id, user_id)) is not request:
            return

        # a reconnect builds a second menu, which may have closed this request already
        if all(row["prompt_id"] != request.prompt_id for row in self._open_requests()):
            del self._requests[(chat_id, user_id)]
            return

        await self._adapter.delete_message_confirmed(str(chat_id), str(request.prompt_id))
        retry: InlineKeyboardButton = button("Try again", "key", request.slug) if request.slug else button("Try again", "add")
        await self._render(request.menu, screen=("No reply for 10 minutes.", InlineKeyboardMarkup([[retry, button("‹ Back", "list")]])))

    async def _cancel(self, *, chat_id: int, user_id: int) -> None:
        request: KeyRequest | None = self._requests.pop((chat_id, user_id), None)
        if request is not None:
            with database() as db:
                db.execute("DELETE FROM key_requests WHERE chat_id=? AND user_id=?", (chat_id, user_id))
            await self._adapter.delete_message_confirmed(str(chat_id), str(request.prompt_id))

    async def _open(self, menu: Message, *, slug: str) -> None:
        row: sqlite3.Row | None = provider_row(slug)
        if row is None:
            await self._render(menu, screen=list_screen())
            return
        if not row["enabled"]:
            await self._render(menu, screen=provider_screen(row, status="Turned off."))
            return

        await self._render(menu, screen=provider_screen(row, status="Loading models…"))
        # a new key or the free filter changes the list `/model` has cached
        await asyncio.to_thread(clear_provider_models_cache)
        count: int | None = await count_models(slug)
        status: str = f"{URL(row['endpoint']).host} isn't answering or rejects the key." if count is None else f"{count} {'free ' if row['free_only'] else ''}models in /model."
        await self._render(menu, screen=provider_screen(row, status=status))

    async def _render(self, menu: Message, *, screen: Screen) -> None:
        text, keyboard = screen
        try:
            await self._adapter._bot.edit_message_text(text, chat_id=menu.chat_id, message_id=menu.message_id, reply_markup=keyboard, disable_web_page_preview=True)
        except TelegramError:
            return  # the menu was deleted or already shows this screen

        self._adapter._dm_prompt_index.remember(keyboard, menu)
