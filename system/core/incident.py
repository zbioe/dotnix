"""Keep a short record of the previous boot if the kernel reported a fault."""

import json
import os
import re
import subprocess
from pathlib import Path

pattern = "ring .*timeout|GPU reset begin|hard LOCKUP|soft lockup - CPU|Kernel panic|Out of memory: Killed"
journal = subprocess.run(
    [
        "journalctl",
        "-q",
        "-k",
        "-b",
        "-1",
        "--no-pager",
        "-o",
        "json",
        "--output-fields=MESSAGE,_BOOT_ID",
        "-g",
        f"^Linux version |^Command line: |{pattern}",
    ],
    capture_output=True,
    text=True,
    check=False,
    env={**os.environ, "LC_ALL": "C"},
)
if journal.returncode and "No journal boot entry" not in journal.stderr:
    raise SystemExit(journal.stderr)
events = []
report = {}
for line in journal.stdout.splitlines():
    row = json.loads(line)
    message = row["MESSAGE"]
    if not isinstance(message, str):
        continue
    if message.startswith("Linux version "):
        report["kernel"] = message.split()[2]
    elif message.startswith("Command line: "):
        # Never save the whole command line. Keep just the system and GPU settings.
        report["parameters"] = [
            p for p in message.split() if p.startswith(("init=/nix/store/", "amdgpu."))
        ]
    elif re.search(pattern, message, re.I):
        report["boot"] = row["_BOOT_ID"]
        events.append(
            {"time_us": int(row["__REALTIME_TIMESTAMP"]), "message": message[:512]}
        )
if events:
    directory = Path(os.environ["STATE_DIRECTORY"])
    directory.mkdir(exist_ok=True)
    path = directory / f"incident-{report['boot']}.json"
    path.write_text(json.dumps(dict(report, events=events[-50:]), indent=2) + "\n")
    for old in sorted(
        directory.glob("incident-*.json"), key=lambda f: f.stat().st_mtime, reverse=True
    )[20:]:
        old.unlink()
