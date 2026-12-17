"""Read-only health checks for a running dotnix system."""

import argparse
import json
import platform
import subprocess
import time
from pathlib import Path


def command(*args):
    result = subprocess.run(
        args, capture_output=True, text=True, timeout=8, errors="replace"
    )
    if result.returncode:
        raise ValueError(
            result.stderr.strip() or f"{args[0]} exited {result.returncode}"
        )
    return result.stdout.strip()


def age(path, hours):
    elapsed = (time.time() - path.stat().st_mtime) / 3600
    return 0 <= elapsed <= hours, f"{elapsed:.1f} h ago"


def restore(folder):
    result = (folder / "last-verify-result").read_text().strip()
    recent, when = age(folder / "last-verify", 32 * 24)
    return result.startswith("ok ") and recent, f"{result} ({when})"


def disks(path):
    data = json.loads(path.read_text())
    devices = data["disks"]
    if not devices:
        raise ValueError("no SMART reports")
    problems = [
        d["name"]
        for d in devices
        if d.get("passed") is not True or d.get("media_errors")
    ]
    problems += [s["path"] for s in data["scrubs"] if s.get("errors")]
    recent, when = age(path, 48)
    return recent and not problems, (
        ", ".join(problems) or f"{len(devices)} disk(s)"
    ) + ", " + when


def units(*scope):
    failed = command(
        "systemctl", *scope, "--failed", "--plain", "--no-legend", "--no-pager"
    )
    return not failed, ", ".join(
        line.split()[0] for line in failed.splitlines() if line.strip()
    ) or "none failed"


def incidents(verbose):
    pattern = "ring .*timeout|GPU reset begin|hard LOCKUP|soft lockup - CPU|Kernel panic|Out of memory: Killed"
    events = command(
        "journalctl",
        "--no-pager",
        "-q",
        "_TRANSPORT=kernel",
        "--since=-7days",
        "-g",
        pattern,
        "-n",
        "20",
        "-o",
        "short-iso",
    )
    if not events:
        if not command(
            "journalctl", "-q", "_TRANSPORT=kernel", "-n", "1", "--no-pager"
        ):
            raise ValueError("kernel journal unavailable")
        return True, "no matching kernel events in 7 days"
    return False, events if verbose else events.splitlines()[0] + " (see --verbose)"


def secure_boot():
    path = Path(
        "/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
    )
    enabled = path.read_bytes()[4:] == b"\x01"
    return enabled, "enabled" if enabled else "disabled"


def units_status(name):
    status = command("systemctl", "show", "-p", "ActiveState", "--value", name)
    return status == "active", status


def battery(path):
    charge = int((path / "capacity").read_text())
    status = (path / "status").read_text().strip()
    return charge >= 10 or status != "Discharging", f"{charge}% · {status}"


def checks(verbose):
    home = Path.home()
    settings = Path("/etc/dotnix-health.json")
    config = json.loads(settings.read_text()) if settings.exists() else {}
    backup = Path(config.get("backup") or "/var/lib/nodatacow/backup")
    profile = home / ".local/state/nix/profiles/home-manager"
    for path in sorted(Path("/sys/class/power_supply").glob("BAT*")):
        yield path.name, lambda path=path: battery(path)
    if config.get("bluetooth", False):
        yield "bluetooth", lambda: units_status("bluetooth.service")
    yield "system", units
    yield "user", lambda: units("--user")
    yield "home", lambda: (profile.exists(), profile.readlink().name)
    yield "disk", lambda: disks(Path("/var/lib/disk-health/status.json"))
    if config.get("backup", True):
        yield "backup", lambda: age(backup / "last-success", 48)
        yield "restore", lambda: restore(backup)
    if config.get("secureBoot", Path("/sys/firmware/efi").exists()):
        yield "secure boot", secure_boot
    if config.get(
        "installTest", Path("/etc/systemd/system/install-test.timer").exists()
    ):
        yield (
            "install VM",
            lambda: age(home / ".local/state/dotnix/install-success", 72),
        )
    yield "incidents", lambda: incidents(verbose)


def report(probes):
    rows = []
    for name, probe in probes:
        try:
            ok, detail = probe()
            status = "ok" if ok else "warn"
        except (
            OSError,
            ValueError,
            KeyError,
            TypeError,
            AttributeError,
            subprocess.TimeoutExpired,
        ) as error:
            status, detail = "unknown", str(error)
        rows.append(dict(name=name, status=status, detail=detail))
    return rows


def main():
    parser = argparse.ArgumentParser(prog="dotnix")
    sub = parser.add_subparsers(required=True)
    doctor = sub.add_parser("doctor", help=__doc__)
    doctor.add_argument("--json", action="store_true")
    doctor.add_argument(
        "--verbose", action="store_true", help="show up to 20 kernel events"
    )
    args = parser.parse_args()
    try:
        rows = report(checks(args.verbose))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    data = dict(
        host=platform.node(),
        kernel=platform.release(),
        system=Path("/run/current-system").resolve().name,
        checks=rows,
    )
    if args.json:
        print(json.dumps(data))
    else:
        print(f"{data['host']}  ·  {data['kernel']}  ·  {data['system']}\n")
        for row in rows:
            print(f"{row['status']:7}  {row['name']:12}  {row['detail']}")
    return int(any(row["status"] != "ok" for row in rows))


if __name__ == "__main__":
    raise SystemExit(main())
