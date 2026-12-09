"""Unwrap TUI-wrapped paragraphs while preserving markdown structure."""

import re
import sys

FENCE_RE = re.compile(r"^\s*(`{3,}|~{3,})")
LIST_RE = re.compile(r"^(\s*)(?:[-*+•◦▪▸]|\d{1,3}[.)])\s+")
HEADING_RE = re.compile(r"^\s*#{1,6}\s+")
HR_RE = re.compile(r"^\s*(?:[-*_]\s*){3,}$|^\s*[─━═]{3,}\s*$")
QUOTE_RE = re.compile(r"^(\s*(?:>\s*)+)(.*)$")
TABLE_RE = re.compile(r"^\s*[|│┌┐└┘├┤┬┴┼╭╮╰╯]")


def strip_margin(line: str, margin: int) -> str:
    if not line or margin <= 0:
        return line
    lead = len(line) - len(line.lstrip(" "))
    return line[min(lead, margin) :]


def unwrap(text: str) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    lines = [line.rstrip(" \t") for line in text.splitlines()]

    while lines and not lines[0]:
        lines.pop(0)
    while lines and not lines[-1]:
        lines.pop()

    non_empty = [line for line in lines if line]
    if not non_empty:
        return ""

    indents = [len(line) - len(line.lstrip(" ")) for line in non_empty]
    if len(indents) >= 2 and indents[0] == 0 and not FENCE_RE.match(non_empty[0]):
        margin = min(indents[1:])
    else:
        margin = min(indents)

    lines = [strip_margin(line, margin) for line in lines]

    out: list[str] = []
    in_fence: str | None = None
    mode = "none"
    quote_depth = 0

    for line in lines:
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
                out[-1] = out[-1] + " " + body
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
            out[-1] = out[-1] + " " + line.strip()
        else:
            out.append(line.strip())
            mode = "para"

    return "\n".join(out)


if __name__ == "__main__":
    sys.stdout.write(unwrap(sys.stdin.read()))
