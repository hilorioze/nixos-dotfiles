import contextlib
import json
import os
import shlex
import time

from test_driver.machine import QemuMachine

# a unit ended in failure, a restart that follows included | a job of a unit failed
FAILURE_MESSAGES: list[str] = ["d9b373ed55a64feb8242e02dbe79a49c", "be02cf6855d2428ba40df7e9d022f03d"]


def boot(machine: QemuMachine) -> None:
    machine.start()

    # the driver gives the vm's shell 5 minutes, which an emulated boot outlasts; each further try waits as long again
    for _ in range(5):
        with contextlib.suppress(RuntimeError):
            machine.connect()

            return

    machine.connect()


def settle(machine: QemuMachine, *, slowdown: int) -> None:
    # units that keep restarting keep the boot and the job queue going, so each wait ends after a bound
    machine.succeed(f"timeout {600 * slowdown} systemctl is-system-running --wait || true", timeout=600 * slowdown + 60)
    machine.succeed(f"timeout {120 * slowdown} sh -c 'until [ -z \"$(systemctl list-jobs --no-legend)\" ]; do sleep 1; done' || true", timeout=120 * slowdown + 60)


def read_cursor(machine: QemuMachine) -> str:
    return machine.succeed("journalctl --lines=0 --show-cursor --quiet").strip().removeprefix("-- cursor: ")


def read_failures(machine: QemuMachine, *, cursor: str | None) -> dict[str, str]:
    since: str = "--boot" if cursor is None else f"--after-cursor='{cursor}'"
    matches: str = " + ".join(f"MESSAGE_ID={message}" for message in FAILURE_MESSAGES)
    entries: list[dict[str, str]] = [json.loads(line) for line in machine.succeed(f"journalctl {since} --output=json {matches}").splitlines()]

    # a job dropped as unnecessary is logged under the same id as a failed one
    units: set[str] = {unit for entry in entries if entry.get("JOB_RESULT") != "collected" and (unit := entry.get("UNIT") or entry.get("USER_UNIT"))}

    # a unit still starting once the waits end counts too
    units |= {job.split()[1] for job in machine.succeed("systemctl list-jobs --no-legend").splitlines() if job.split()[3] == "running"}

    failures: dict[str, str] = {}
    for unit in sorted(units):
        quoted_unit: str = shlex.quote(unit)  # device units have backslashes in their names
        failures[unit] = machine.succeed(f"journalctl {since} --unit={quoted_unit} --user-unit={quoted_unit} --lines=30 --no-pager")

    return failures


def is_failed(machine: QemuMachine, *, unit: str) -> bool:
    states: list[str] = machine.succeed(f"systemctl show --property=ActiveState --property=SubState --value {shlex.quote(unit)}").split()

    # failed, waiting to restart after a failure, or still starting
    return "failed" in states or "auto-restart" in states or "activating" in states


def report(*, title: str, failures: dict[str, str]) -> None:
    print(f"{title}: {', '.join(failures) or 'no failed units'}")
    for unit, journal in failures.items():
        print(f"--- {unit}\n{journal}")


def check_fresh(machine: QemuMachine, *, slowdown: int) -> dict[str, object]:
    boot(machine)
    settle(machine, slowdown=slowdown)

    failures: dict[str, str] = read_failures(machine, cursor=None)
    report(title="cold boot", failures=failures)

    # a boot whose units keep restarting never finishes, and `systemd-analyze` says so
    boot_time: str = machine.execute("systemd-analyze time")[1].strip()
    machine.shutdown()

    return {"boot_time": boot_time, "failures": failures}


def check_upgrade(machine: QemuMachine, *, toplevel: str, slowdown: int) -> dict[str, object]:
    boot(machine)
    settle(machine, slowdown=slowdown)

    report(title="boot before the switch", failures=read_failures(machine, cursor=None))

    cursor: str = read_cursor(machine)
    started: float = time.monotonic()
    status, output = machine.execute(f"{toplevel}/bin/switch-to-configuration test 2>&1")
    switch_time: float = time.monotonic() - started
    print(f"switch-to-configuration exited {status} after {switch_time:.0f}s:\n{output}")

    settle(machine, slowdown=slowdown)

    # a switch kills a starting unit it restarts and starts in one go; the status of `switch-to-configuration` judges such a blip, the units left failed judge the rest
    failures: dict[str, str] = read_failures(machine, cursor=cursor)
    recovered: dict[str, str] = {unit: journal for unit, journal in failures.items() if not is_failed(machine, unit=unit)}
    left_failed: dict[str, str] = {unit: journal for unit, journal in failures.items() if unit not in recovered}

    report(title="switch, units left failed", failures=left_failed)
    report(title="switch, units failed and recovered", failures=recovered)

    machine.shutdown()

    return {"switch_status": status, "switch_time": switch_time, "failures": left_failed, "recovered": recovered}


def reset_tailnet(world: QemuMachine) -> None:
    # the control plane hands out addresses in order; start it empty, so the upgraded vm gets the address the fresh one had
    world.succeed("systemctl stop headscale.service")
    world.succeed("rm /var/lib/headscale/db.sqlite*")

    world.succeed("systemctl restart tailnet.service")


def start_world(world: QemuMachine, *, tailnet: bool) -> None:
    world.start()
    world.wait_for_unit("tailnet.service" if tailnet else "multi-user.target")


def show(*, world: QemuMachine, fresh: QemuMachine, tailnet: bool) -> None:
    start_world(world, tailnet=tailnet)

    fresh.start()
    fresh.wait_for_shutdown()


def main(*, world: QemuMachine, fresh: QemuMachine, upgraded: QemuMachine | None, toplevel: str, tailnet: bool, slowdown: int) -> None:
    start_world(world, tailnet=tailnet)

    fresh_report: dict[str, object] = check_fresh(fresh, slowdown=slowdown)

    if upgraded is not None and tailnet:
        reset_tailnet(world)

    upgrade_report: dict[str, object] | None = None if upgraded is None else check_upgrade(upgraded, toplevel=toplevel, slowdown=slowdown)

    with open(f"{os.environ['out']}/report.json", "w") as file:
        json.dump({"fresh": fresh_report, "upgrade": upgrade_report}, file, indent=2)

    assert not fresh_report["failures"], "units failed on cold boot"
    assert upgrade_report is None or (upgrade_report["switch_status"] == 0 and not upgrade_report["failures"]), "the switch failed or units failed during it"
