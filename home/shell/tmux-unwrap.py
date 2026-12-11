"""Unwrap TUI-wrapped paragraphs while preserving markdown structure.

Also undoes what Claude Code draws: the bar before a quote's lines, the dot
before a reply, and URLs cut where they reached the screen's edge.
"""

import re
import sys

FENCE_RE = re.compile(r"^\s*(`{3,}|~{3,})")
LIST_RE = re.compile(r"^(\s*)(?:[-*+•◦▪▸]|\d{1,3}[.)])\s+")
HEADING_RE = re.compile(r"^\s*#{1,6}\s+")
HR_RE = re.compile(r"^\s*(?:[-*_]\s*){3,}$|^\s*[─━═]{3,}\s*$")
QUOTE_RE = re.compile(r"^(\s*(?:>\s*)+)(.*)$")
TABLE_RE = re.compile(r"^\s*[|│┌┐└┘├┤┬┴┼╭╮╰╯]")
BAR_RE = re.compile(r"^(\s*)[▎▍▌▏┃](?: |$)")
BULLET_RE = re.compile(r"^(\s*)[⏺●] ")
URL_RE = re.compile(r"(?:[a-z][a-z0-9+.-]*://|www\.)\S+$", re.IGNORECASE)


def strip_margin(line: str, margin: int) -> str:
    if not line or margin <= 0:
        return line
    lead = len(line) - len(line.lstrip(" "))
    return line[min(lead, margin) :]


def undecorate(lines: list[str]) -> list[str]:
    """The quote bars and the reply's dot become spaces (same column)."""
    out = []
    first = True
    for line in lines:
        m = BAR_RE.match(line)
        if m:
            line = m.group(1) + "  " + line[m.end() :]
        elif first:
            m = BULLET_RE.match(line)
            if m:
                line = m.group(1) + "  " + line[m.end() :]
        if line.strip():
            first = False
        out.append(line.rstrip(" \t"))
    return out


def join(prev: str, cur: str, prev_full: bool) -> str:
    """A URL cut at the screen's edge goes on without a space."""
    if prev_full and URL_RE.search(prev) and cur and not cur[0].isspace():
        return prev + cur
    return prev + " " + cur


def unwrap(text: str) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    raw = [line.rstrip(" \t") for line in text.splitlines()]
    # the screen's width: a line that filled it was cut there, mid-word
    # when the word (a URL) didn't fit in what was left
    width = max((len(line) for line in raw), default=0)
    rows = list(zip(undecorate(raw), (len(line) >= width - 1 for line in raw)))

    while rows and not rows[0][0]:
        rows.pop(0)
    while rows and not rows[-1][0]:
        rows.pop()

    non_empty = [line for line, _ in rows if line]
    if not non_empty:
        return ""

    indents = [len(line) - len(line.lstrip(" ")) for line in non_empty]
    if len(indents) >= 2 and indents[0] == 0 and not FENCE_RE.match(non_empty[0]):
        margin = min(indents[1:])
    else:
        margin = min(indents)

    out: list[str] = []
    in_fence: str | None = None
    mode = "none"
    quote_depth = 0
    prev_full = False

    for line, full in rows:
        line = strip_margin(line, margin)
        was_full, prev_full = prev_full, full

        if in_fence is not None:
            out.append(line)
            stripped = line.lstrip(" ")
            if (
                stripped.startswith(in_fence)
                and stripped.lstrip(in_fence[0]).strip() == ""
            ):
                in_fence = None
                mode = "none"
            continue

        if not line.strip():
            out.append("")
            mode = "none"
            continue

        m = FENCE_RE.match(line)
        if m:
            in_fence = m.group(1)
            out.append(line)
            mode = "none"
            continue

        if HEADING_RE.match(line) or HR_RE.match(line) or TABLE_RE.match(line):
            out.append(line)
            mode = "none"
            continue

        m = QUOTE_RE.match(line)
        if m:
            prefix, body = m.group(1), m.group(2).strip()
            depth = prefix.count(">")
            if (
                not body
                or LIST_RE.match(body)
                or HEADING_RE.match(body)
                or FENCE_RE.match(body)
            ):
                out.append(line)
                mode = "none"
            elif mode == "quote" and quote_depth == depth:
                out[-1] = join(out[-1], body, was_full)
            else:
                out.append(line)
                mode = "quote"
                quote_depth = depth
            continue

        if LIST_RE.match(line):
            out.append(line)
            mode = "list"
            continue

        indent = len(line) - len(line.lstrip(" "))
        if mode == "code":
            if indent >= 4:
                out.append(line)
                continue
            mode = "none"
        elif mode == "none" and indent >= 4:
            out.append(line)
            mode = "code"
            continue

        if mode in ("para", "list"):
            out[-1] = join(out[-1], line.strip(), was_full)
        else:
            out.append(line.strip())
            mode = "para"

    return "\n".join(out)


if __name__ == "__main__":
    sys.stdout.write(unwrap(sys.stdin.read()))
