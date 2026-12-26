# pyright: reportMissingImports=false
# kurigram comes in the version of `hilot`'s lock file, which the devenv doesn't have

import hashlib
import json
import os
import time
from collections.abc import Callable
from io import BytesIO
from socketserver import StreamRequestHandler, ThreadingTCPServer

from pyrogram.crypto import aes
from pyrogram.crypto.mtproto import kdf
from pyrogram.raw import functions, types
from pyrogram.raw.core import FutureSalt, FutureSalts, Int, Long, Message, MsgContainer, TLObject, Vector

# id of an authorization key -> the key, one per signed-in account
TELEGRAM_AUTH_KEYS: dict[bytes, bytes] = {hashlib.sha1(key.encode()).digest()[-8:]: key.encode() for key in json.loads(os.environ["TELEGRAM_AUTH_KEYS"])}


def make_user(auth_key: bytes) -> types.User:
    return types.User(id=int.from_bytes(auth_key[:4]), is_self=True, access_hash=0, first_name="host-vm-check", status=types.UserStatusOffline(was_online=0))


# what an account nobody writes to gets from telegram
RESULTS: dict[type[TLObject], Callable[[bytes], bytes]] = {
    functions.help.GetConfig: lambda auth_key: types.DataJSON(data="{}").write(),  # kurigram waits for the answer and reads nothing from it
    functions.updates.GetState: lambda auth_key: types.updates.State(pts=1, qts=0, date=int(time.time()), seq=1, unread_count=0).write(),
    functions.updates.GetDifference: lambda auth_key: types.updates.DifferenceEmpty(date=int(time.time()), seq=1).write(),
    functions.users.GetUsers: lambda auth_key: Vector([make_user(auth_key)]),
    functions.users.GetFullUser: lambda auth_key: types.users.UserFull(
        full_user=types.UserFull(id=make_user(auth_key).id, settings=types.PeerSettings(), notify_settings=types.PeerNotifySettings(), common_chats_count=0),
        chats=[],
        users=[make_user(auth_key)],
    ).write(),
}


def encrypt(data: bytes, *, auth_key: bytes) -> bytes:
    data += os.urandom(-(len(data) + 12) % 16 + 12)

    message_key: bytes = hashlib.sha256(auth_key[96:128] + data).digest()[8:24]

    return message_key + aes.ige256_encrypt(data, *kdf(auth_key, message_key, False))


def decrypt(data: bytes, *, auth_key: bytes) -> BytesIO:
    return BytesIO(aes.ige256_decrypt(data[16:], *kdf(auth_key, data[:16], True)))


# a client connection of mtproto's abridged transport
class ConnectionHandler(StreamRequestHandler):
    def handle(self) -> None:
        self.rfile.read(1)  # the byte that names the transport

        while packet := self.read_packet():
            auth_key: bytes = TELEGRAM_AUTH_KEYS[packet[:8]]

            data: BytesIO = decrypt(packet[8:], auth_key=auth_key)
            data.read(8)  # the salt; any is fine
            session_id: bytes = data.read(8)
            message: Message = Message.read(data)

            for request in message.body.messages if isinstance(message.body, MsgContainer) else [message]:
                if body := self.answer(request, auth_key=auth_key):
                    message_id: int = int(time.time() * 2**32) & ~0b11 | 1  # the client sets its clock by it; an answer's id is 1 modulo 4

                    answer: bytes = Long(0) + session_id + Long(message_id) + Int(0) + Int(len(body)) + body

                    self.write_packet(packet[:8] + encrypt(answer, auth_key=auth_key))

    def answer(self, message: Message, *, auth_key: bytes) -> bytes | None:
        request: TLObject = message.body

        if isinstance(request, types.MsgsAck):
            return None

        if isinstance(request, functions.Ping | functions.PingDelayDisconnect):
            return types.Pong(msg_id=message.msg_id, ping_id=request.ping_id).write()

        if isinstance(request, functions.GetFutureSalts):
            now: int = int(time.time())

            return FutureSalts(message.msg_id, now, [FutureSalt(now, now + 24 * 60 * 60, 0)]).write()

        # the first request of a connection comes wrapped in the client's version and device
        while isinstance(request, functions.InvokeWithLayer | functions.InitConnection):
            request = request.query

        make_result: Callable[[bytes], bytes] | None = RESULTS.get(type(request))
        if make_result is None:
            print(f"no answer to {request.QUALNAME}", flush=True)

        result: bytes = make_result(auth_key) if make_result else types.RpcError(error_code=400, error_message="METHOD_INVALID").write()

        return Int(types.RpcResult.ID, False) + Long(message.msg_id) + result

    # lengths are in words of 4 bytes, in one byte or in three after `0x7f`
    def read_packet(self) -> bytes:
        length: int = int.from_bytes(self.rfile.read(1))
        if length == 0x7F:
            length = int.from_bytes(self.rfile.read(3), "little")

        return self.rfile.read(length * 4)

    def write_packet(self, packet: bytes) -> None:
        length: int = len(packet) // 4

        self.wfile.write((bytes([length]) if length < 0x7F else b"\x7f" + length.to_bytes(3, "little")) + packet)


class TelegramServer(ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main() -> None:
    TelegramServer(("127.0.0.1", 8443), ConnectionHandler).serve_forever()


if __name__ == "__main__":
    main()
