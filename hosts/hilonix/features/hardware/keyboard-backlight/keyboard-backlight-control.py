import argparse
import fcntl
import functools
import operator
import time
from pathlib import Path
from typing import BinaryIO

DEVICE_PATH: Path = Path("/dev/keyboard-backlight")

# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razercommon.h#L135-L146
REPORT_SIZE: int = 90
CHECKSUM_OFFSET: int = 88

# https://github.com/torvalds/linux/blob/c03c1a14507dfaf8b856c2608f9ac216021fc222/include/uapi/linux/hidraw.h#L40
HIDIOCSFEATURE: int = (3 << 30) | ((REPORT_SIZE + 1) << 16) | (ord("H") << 8) | 0x06

# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razercommon.h#L44-L52
NO_STORAGE: int = 0x00
PERSISTENT_STORAGE: int = 0x01
NO_LED: int = 0x00
BACKLIGHT_LED: int = 0x05

MATRIX_ROWS: int = 6
MATRIX_COLUMNS: int = 22


def parse_arguments() -> argparse.Namespace:
    parser: argparse.ArgumentParser = argparse.ArgumentParser()
    subparsers: argparse._SubParsersAction = parser.add_subparsers(dest="command", required=True)

    store_parser: argparse.ArgumentParser = subparsers.add_parser("store")
    store_parser.add_argument("--color", type=bytes.fromhex, required=True)
    store_parser.add_argument("--brightness", type=int, required=True)

    show_parser: argparse.ArgumentParser = subparsers.add_parser("show")
    show_parser.add_argument("--color", type=bytes.fromhex, required=True)
    show_parser.add_argument("--repeat-interval", type=float)

    arguments: argparse.Namespace = parser.parse_args()

    return arguments


def build_report(*, command: int, data_size: int, data: bytes) -> bytes:
    header: bytes = bytes([0x00, 0x1F, 0x00, 0x00, 0x00, data_size, 0x0F, command])  # status, transaction id, remaining packets (2 bytes), protocol type, data size, command class, command id

    report: bytearray = bytearray((header + data).ljust(REPORT_SIZE, b"\x00"))
    report[CHECKSUM_OFFSET] = functools.reduce(operator.xor, report[2:CHECKSUM_OFFSET])

    return bytes(report)


# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razerchromacommon.c#L511-L520
def build_static_report(color: bytes) -> bytes:
    return build_report(command=0x02, data_size=0x09, data=bytes([PERSISTENT_STORAGE, BACKLIGHT_LED, 0x01, 0x00, 0x00, 0x01]) + color)


# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razerchromacommon.c#L714-L723
def build_brightness_report(brightness: int) -> bytes:
    return build_report(command=0x04, data_size=0x03, data=bytes([PERSISTENT_STORAGE, BACKLIGHT_LED, brightness]))


# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razerchromacommon.c#L746-L776
def build_row_report(row: int, *, color: bytes) -> bytes:
    return build_report(command=0x03, data_size=0x47, data=bytes([0x00, 0x00, row, 0, MATRIX_COLUMNS - 1]) + color * MATRIX_COLUMNS)


# https://github.com/openrazer/openrazer/blob/1ef8a91712906a89fd332a2ed62bbd105315d6d1/driver/razerchromacommon.c#L703-L706
def build_custom_effect_report() -> bytes:
    return build_report(command=0x02, data_size=0x0C, data=bytes([NO_STORAGE, NO_LED, 0x08]))


def build_frame(color: bytes) -> list[bytes]:
    rows: list[bytes] = [build_row_report(row, color=color) for row in range(MATRIX_ROWS)]

    return [*rows, build_custom_effect_report()]


def send_reports(device: BinaryIO, *, reports: list[bytes]) -> None:
    for report in reports:
        fcntl.ioctl(device, HIDIOCSFEATURE, b"\x00" + report)  # the leading zero stands for the missing report id

        time.sleep(0.001)  # openrazer waits 0.6-0.8 ms after each report


def main() -> None:
    arguments: argparse.Namespace = parse_arguments()

    with DEVICE_PATH.open("r+b", buffering=0) as device:
        if arguments.command == "store":
            send_reports(device, reports=[build_static_report(arguments.color), build_brightness_report(arguments.brightness)])

            return

        frame: list[bytes] = build_frame(arguments.color)

        send_reports(device, reports=frame)

        # after a resume the keyboard stays dark for a while whatever it gets, and nothing tells when it shows frames again
        while arguments.repeat_interval is not None:
            time.sleep(arguments.repeat_interval)

            send_reports(device, reports=frame)


if __name__ == "__main__":
    main()
