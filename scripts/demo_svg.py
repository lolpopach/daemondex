#!/usr/bin/env python3
"""Run commands in a terminal and write what they print, unedited, to docs/demo.svg.

  python3 scripts/demo_svg.py .build/release/daemondex mediaanalysisd
"""
import html, os, pty, re, sys
from common import ROOT

LINE, LEFT = 19, 22


def record(command):
    out = bytearray()

    def read(fd):
        data = os.read(fd, 65536)
        out.extend(data)
        return data

    os.environ.update(TERM="xterm-256color")
    os.environ.pop("NO_COLOR", None)
    code = pty.spawn(command, read)
    if code:
        sys.exit(f"the command failed ({code})")
    return out.decode().replace("\r\n", "\n").rstrip("\n").split("\n")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__.strip())
    lines = record(sys.argv[1:])
    shown = " ".join([os.path.basename(sys.argv[1])] + sys.argv[2:])
    rows, style = [], ""
    for i, line in enumerate(lines):
        spans = []
        for part in re.split(r"(\x1b\[\d*m)", line):
            if m := re.fullmatch(r"\x1b\[(\d*)m", part):
                style = {"1": ' class="b"', "2": ' class="d"'}.get(m[1], "")
            elif part:
                spans.append(f"<tspan{style}>{html.escape(part)}</tspan>")
        rows.append(f'<text x="{LEFT}" y="{58 + LINE * i}">{"".join(spans)}</text>')
    width, height = max(800, 2 * LEFT + 8 * max(len(re.sub(r"\x1b\[\d*m", "", l)) for l in lines)), 58 + LINE * len(lines)
    label = f"Terminal output of: {shown}. " + re.sub(r"\x1b\[\d*m|\s+", " ", " ".join(lines[:5]))
    (ROOT / "docs/demo.svg").write_text(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" role="img" aria-label="{html.escape(label)}">
<style>
text {{ font: 13px ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; fill: #d9d9d9; white-space: pre }}
.b {{ font-weight: 700; fill: #ffe600 }} .d {{ fill: #9a9a9a }}
.out {{ animation: show 1.2s steps(1) }} @keyframes show {{ from {{ opacity: 0 }} to {{ opacity: 1 }} }}
@media (prefers-reduced-motion: reduce) {{ .out {{ animation: none }} }}
</style>
<rect width="100%" height="100%" rx="6" fill="#161616"/>
<text x="{LEFT}" y="30"><tspan class="d">$ </tspan>{html.escape(shown)}</text>
<g class="out">
{chr(10).join(rows)}
</g>
</svg>
''')
    print(f"docs/demo.svg, {len(lines)} lines")


if __name__ == "__main__":
    main()
