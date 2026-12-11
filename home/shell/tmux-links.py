"""The links in a pane's capture (tmux capture-pane -p -e -J), newest first.

Both kinds: hyperlinks (OSC 8, whole whatever their text shows, as Claude
Code writes them) and URLs in the text, put back together where they were
cut at the screen's edge (argv[1]: the pane's width). file:// ones become
paths.
"""

import re
import sys
from urllib.parse import unquote, urlparse

OSC8_RE = re.compile(r"\x1b\]8;[^;\x07\x1b]*;([^\x07\x1b]+)")
ESC_RE = re.compile(
    r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;:?<>=]*[ -/]*[@-~]|\x1b[@-_]"
)
URL_RE = re.compile(
    r"(?:https?|ftp|file)://[^\s<>\"'`]+|www\.[^\s<>\"'`]+", re.IGNORECASE
)
TRAIL = ".,;:!?)]}'\""


def tidy(url: str) -> str:
    # the sentence's punctuation after it; a ) only when it closes nothing
    while url and url[-1] in TRAIL:
        if url[-1] == ")" and url.count("(") >= url.count(")"):
            break
        url = url[:-1]
    if url.startswith("file://"):
        return unquote(urlparse(url).path)
    return url


def links(capture: str, width: int) -> list[str]:
    rows = capture.splitlines()
    lines = [ESC_RE.sub("", row).rstrip() for row in rows]
    found: list[str] = []
    for i, line in enumerate(lines):
        hyper = OSC8_RE.findall(rows[i])
        found += hyper
        for m in URL_RE.finditer(line):
            url = m.group(0)
            # cut at the edge: the next line's first word goes on with it
            at_edge = m.end() == len(line)
            j = i
            while at_edge and len(lines[j]) >= width - 1 and j + 1 < len(lines):
                nxt = lines[j + 1].lstrip()
                piece = nxt.split(" ", 1)[0]
                if not piece:
                    break
                url += piece
                at_edge = piece == nxt
                j += 1
            # a hyperlink's own text, maybe cut: the hyperlink has it whole
            if not any(h.startswith(tidy(url)) for h in hyper):
                found.append(url)

    seen: set[str] = set()
    out: list[str] = []
    for url in reversed(found):
        url = tidy(url)
        if url and url not in seen:
            seen.add(url)
            out.append(url)
    return out


if __name__ == "__main__":
    width = int(sys.argv[1]) if len(sys.argv) > 1 else 0
    for url in links(sys.stdin.read(), width):
        print(url)
