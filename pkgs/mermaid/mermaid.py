"""View a Mermaid file, pipe, clipboard or the latest diagram in a tmux pane."""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import termios
import tty
from pathlib import Path

FENCE = re.compile(r"(?ims)^[ \t]*```mermaid[ \t]*\n(.*?)^[ \t]*```[ \t]*$")
HEADER = re.compile(
    r"^(?:graph|flowchart)\s+(?:TD|TB|LR|RL|BT)\b|^(?:sequenceDiagram|classDiagram|stateDiagram(?:-v2)?|erDiagram|journey|gantt|pie|mindmap|gitGraph|timeline|quadrantChart|block-beta|architecture-beta|xychart-beta|sankey-beta|kanban|packet-beta|requirementDiagram)\b"
)


def extract(text, pane=False):
    text = text.replace("\r", "")
    if not pane:
        blocks = FENCE.findall(text)
        return (blocks[-1] if blocks else text).strip()
    lines = text.splitlines()
    for index in range(len(lines) - 1, -1, -1):
        header = lines[index].lstrip(" │┃•")
        if not HEADER.match(header):
            continue
        indent = len(lines[index]) - len(header)
        block = [header]
        for raw in lines[index + 1 :]:
            line = raw.lstrip("│┃")
            if not line.strip():
                continue
            if line.strip().startswith("```") or HEADER.match(line.strip()):
                break
            if len(line) - len(line.lstrip()) < indent:
                break
            if not line[:indent].strip() and len(line) - len(line.lstrip()) == indent:
                if not re.search(
                    r"[-=~.]{2}|[\[({:>]|^(?:style|class|linkStyle|subgraph|end|participant|%%)\b",
                    line.strip(),
                ):
                    break
            block.append(line[indent:])
        if len(block) > 1:
            return "\n".join(block)
    raise ValueError(
        "No diagram in this pane. Copy the source and run mermaid --clipboard."
    )


def read(*args):
    return subprocess.check_output(args, text=True, timeout=5)


def draw(image, fmt, zoom=1, x=0.5, y=0.5):
    cols, rows = shutil.get_terminal_size((100, 36))
    args = [
        "chafa",
        "-f",
        fmt,
        "--size",
        f"{max(cols - 2, 1)}x{max(rows - 3, 1)}",
        "--scale",
        "max",
    ]
    if fmt == "sixels":
        args.extend(["--passthrough", "none"])
    if zoom == 1:
        subprocess.run([*args, image], check=True)
    else:
        w, h = map(int, read("magick", "identify", "-format", "%w %h", image).split())
        cw, ch = max(1, int(w / zoom)), max(1, int(h / zoom))
        crop = f"{cw}x{ch}+{int(x * (w - cw))}+{int(y * (h - ch))}"
        frame = subprocess.check_output(
            ["magick", image, "-crop", crop, "+repage", "png:-"]
        )
        subprocess.run([*args, "-"], input=frame, check=True)


def view(image, fmt):
    zoom, x, y = 1, 0.5, 0.5
    with open("/dev/tty", "rb", buffering=0) as keyboard:
        old = termios.tcgetattr(keyboard)
        try:
            tty.setcbreak(keyboard)
            print("\033[?1049h\033[?25l", end="")
            while True:
                print("\033[2J\033[H", end="", flush=True)
                draw(image, fmt, zoom, x, y)
                print(
                    f"\r{zoom:g}×   +/- zoom   hjkl pan   0 fit   q close",
                    end="",
                    flush=True,
                )
                key = keyboard.read(1)
                if key in (b"q", b"\x1b", b"\r", b"\n", b""):
                    break
                if key in (b"+", b"="):
                    zoom = min(5, zoom + 0.5)
                if key == b"-":
                    zoom = max(1, zoom - 0.5)
                if key == b"0":
                    zoom, x, y = 1, 0.5, 0.5
                x = min(1, max(0, x + 0.15 * ((key == b"l") - (key == b"h"))))
                y = min(1, max(0, y + 0.15 * ((key == b"j") - (key == b"k"))))
        finally:
            termios.tcsetattr(keyboard, termios.TCSADRAIN, old)
            print("\033[?25h\033[?1049l", end="", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, prog="mermaid")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("file", nargs="?", type=Path)
    source.add_argument("--pane", metavar="ID")
    source.add_argument("--clipboard", action="store_true")
    parser.add_argument("--view", action="store_true", help="interactive zoom and pan")
    parser.add_argument("--format", choices=["sixels", "symbols"])
    args = parser.parse_args()
    if args.pane:
        text = read("tmux", "capture-pane", "-p", "-J", "-S", "-5000", "-t", args.pane)
    elif args.file:
        text = args.file.read_text()
    elif args.clipboard or sys.stdin.isatty():
        text = read("wl-paste", "--type", "text", "--no-newline")
    else:
        text = sys.stdin.read()
    diagram = extract(text, args.pane)
    if not diagram:
        raise ValueError("Empty diagram")
    fmt = args.format or (
        "sixels"
        if sys.stdout.isatty()
        and (os.getenv("TMUX") or os.getenv("TERM", "").startswith("foot"))
        else "symbols"
    )
    if args.view:
        print("Rendering Mermaid…", flush=True)
    with tempfile.TemporaryDirectory(prefix="mermaid-") as folder:
        path = Path(folder) / "graph.mmd"
        path.write_text(diagram)
        image = path.with_suffix(".png")
        config = path.with_suffix(".json")
        config.write_text(
            '{"args":["--host-resolver-rules=MAP * ~NOTFOUND","--disable-background-networking"]}'
        )
        subprocess.run(
            [
                "mmdc",
                "-q",
                "-p",
                config,
                "-i",
                path,
                "-o",
                image,
                "-w",
                "1900",
                "-s",
                "2",
            ],
            check=True,
            timeout=45,
        )
        if args.view:
            view(image, fmt)
        else:
            draw(image, fmt)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"mermaid: {exc}")
