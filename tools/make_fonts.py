#!/usr/bin/env python3
"""Subset the public-domain X11 misc-fixed BDF fonts to the ranges BusyPeasy draws.
usage: python3 -I tools/make_fonts.py <dir with *.bdf> <out dir>"""
import sys, os
RANGES = [(0x20, 0x17F), (0x400, 0x4FF), (0x2010, 0x2027), (0x2030, 0x203A), (0x20AC, 0x20BF),
          (0x2116, 0x2116), (0x2190, 0x21FF), (0x2200, 0x222F), (0x2248, 0x2265), (0x2500, 0x25FF), (0x2600, 0x266F), (0x2713, 0x2717)]
FONTS = ["4x6", "5x7", "5x8", "6x10", "6x13B", "7x13B", "9x15B"]
def keep(cp): return any(a <= cp <= b for a, b in RANGES)
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
for name in FONTS:
    lines = open(os.path.join(src, name + ".bdf"), encoding="latin-1").read().split("\n")
    head, chars, cur, cp = [], [], None, None
    for line in lines:
        if line.startswith("STARTCHAR"):
            cur, cp = [line], None
        elif cur is not None:
            cur.append(line)
            if line.startswith("ENCODING"): cp = int(line.split()[1])
            if line.startswith("ENDCHAR"):
                if cp is not None and keep(cp): chars.append(cur)
                cur = None
        elif not line.startswith("CHARS ") and not line.startswith("ENDFONT"):
            head.append(line)
    with open(os.path.join(out, name + ".bdf"), "w", encoding="latin-1") as f:
        f.write("\n".join(head).rstrip("\n") + "\n")
        f.write("CHARS %d\n" % len(chars))
        for c in chars: f.write("\n".join(c) + "\n")
        f.write("ENDFONT\n")
    print(name, len(chars), "glyphs")
