#!/usr/bin/env python3
"""Makes every Russian string literal in the Swift sources translatable.

The interface is written in Russian; the Russian text is the key of the translation table.
SwiftUI already looks up literals it takes as LocalizedStringKey (Text, Button, Toggle…) — the compiler lists
those in *.stringsdata files. Every other Russian literal is an ordinary String and would stay Russian, so this
tool wraps it:  "текст"  →  L("текст")    and    "текст \\(x)"  →  String(localized: "текст \\(x)").

    python3 -I tools/l10n/localize.py            show what would change
    python3 -I tools/l10n/localize.py --write    change the files
    python3 -I tools/l10n/localize.py --only BusyPeasy/AI   limit to a folder

Run `./build.sh build` first: the tool needs fresh *.stringsdata from a Debug build. It is safe to run again:
literals that are already wrapped are left alone.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CYRILLIC = re.compile("[А-Яа-яЁё]")


def extracted_locations():
    """(file, line, column) of every literal the compiler already treats as localizable."""
    out = set()
    pattern = os.path.join(ROOT, "build", "DerivedData", "Build", "Intermediates.noindex", "BusyPeasy.build", "Debug",
                           "BusyPeasy.build", "Objects-normal", "arm64", "*.stringsdata")
    for path in glob.glob(pattern):
        data = json.load(open(path, encoding="utf-8"))
        source = data.get("source", "")
        for entries in data.get("tables", {}).values():
            for e in entries:
                loc = e.get("location") or {}
                out.add((os.path.realpath(source), loc.get("startingLine"), loc.get("startingColumn")))
    return out


def literals(text):
    """Finds string literals. Yields dicts: start, end (offsets, end is exclusive), line, col, multiline, interpolated, body."""
    out = []
    i, n = 0, len(text)
    line, line_start = 1, 0

    def scan_string(i, hashes):
        """i is at the opening quote(s). Returns (end, interpolated, multiline, nested literals)."""
        nonlocal line, line_start
        multiline = text.startswith('"""', i)
        quote = '"""' if multiline else '"'
        closing = quote + "#" * hashes
        escape = "\\" + "#" * hashes
        j = i + len(quote)
        interpolated = False
        while j < n:
            if text.startswith(closing, j):
                return j + len(closing), interpolated, multiline
            ch = text[j]
            if ch == "\n":
                line += 1
                line_start = j + 1
                j += 1
                continue
            if text.startswith(escape, j):
                k = j + len(escape)
                if k < n and text[k] == "(":
                    interpolated = True
                    j = scan_code(k + 1, stop_paren=True)
                    continue
                j = k + 1
                continue
            j += 1
        return n, interpolated, multiline

    def scan_code(i, stop_paren=False):
        """Scans code from i. With stop_paren, returns right after the matching ')'."""
        nonlocal line, line_start
        depth = 0
        while i < n:
            ch = text[i]
            if ch == "\n":
                line += 1
                line_start = i + 1
                i += 1
            elif text.startswith("//", i):
                while i < n and text[i] != "\n":
                    i += 1
            elif text.startswith("/*", i):
                level = 1
                i += 2
                while i < n and level:
                    if text.startswith("/*", i):
                        level += 1; i += 2
                    elif text.startswith("*/", i):
                        level -= 1; i += 2
                    else:
                        if text[i] == "\n":
                            line += 1; line_start = i + 1
                        i += 1
            elif ch == '"' or (ch == "#" and re.match(r'#+"', text[i:i + 6])):
                hashes = 0
                start = i
                while text[i] == "#":
                    hashes += 1
                    i += 1
                lit_line, lit_col = line, start - line_start + 1
                end, interpolated, multiline = scan_string(i, hashes)
                out.append({"start": start, "end": end, "line": lit_line, "col": lit_col, "multiline": multiline,
                            "interpolated": interpolated, "body": text[start:end]})
                i = end
            elif stop_paren and ch == "(":
                depth += 1
                i += 1
            elif stop_paren and ch == ")":
                if depth == 0:
                    return i + 1
                depth -= 1
                i += 1
            else:
                i += 1
        return i

    scan_code(0)
    return out


def own_text(body):
    """The literal's own characters, without what is inside \\( … ) interpolations."""
    out, i, n = [], 0, len(body)
    while i < n:
        if body[i] == "\\" and i + 1 < n and body[i + 1] == "(":
            depth, i = 0, i + 2
            while i < n:
                if body[i] == "(":
                    depth += 1
                elif body[i] == ")":
                    if depth == 0:
                        i += 1
                        break
                    depth -= 1
                i += 1
            continue
        out.append(body[i])
        i += 1
    return "".join(out)


def line_of(text, offset):
    start = text.rfind("\n", 0, offset) + 1
    end = text.find("\n", offset)
    return text[start:end if end >= 0 else len(text)], offset - start


def should_skip(text, lit):
    """Reasons to leave a literal alone, or None."""
    before = text[max(0, lit["start"] - 40):lit["start"]]
    if re.search(r"(\bL\(|localized:\s*|LocalizationValue\(|verbatim:\s*)$", before):
        return "already localized"
    line, col = line_of(text, lit["start"])
    stripped = line.strip()
    if "print(" in line[:col]:
        return "print"
    if "phrases:" in line:
        return "shortcut phrase"
    if re.search(r"Summary\($", before):
        return "intent summary"
    if stripped.startswith("case "):
        # `case "x":` patterns and `case a = "x"` raw values come before the first colon; values come after it
        head = line[:col]
        if ":" not in re.sub(r'"[^"]*"', "", head):
            return "case pattern or raw value"
    if re.search(r"(#expect|#require|fatalError|assert|precondition)\($", before.rstrip()[-12:] if before else ""):
        return "assertion"
    return None


def process(path, extracted, write):
    text = open(path, encoding="utf-8").read()
    real = os.path.realpath(path)
    inserts = []
    report = []
    # lines between `// l10n:off` and `// l10n:on` are content, not interface (for example the Russian quotes)
    off = []
    start = None
    for m in re.finditer(r"//\s*l10n:(off|on)", text):
        if m.group(1) == "off" and start is None:
            start = m.start()
        elif m.group(1) == "on" and start is not None:
            off.append((start, m.start()))
            start = None
    if start is not None:
        off.append((start, len(text)))
    for lit in literals(text):
        if not CYRILLIC.search(own_text(lit["body"])):
            continue
        if any(a <= lit["start"] < b for a, b in off):
            continue
        if (real, lit["line"], lit["col"]) in extracted:
            continue
        reason = should_skip(text, lit)
        if reason:
            report.append(("skip", lit["line"], reason, lit["body"][:70]))
            continue
        if lit["interpolated"]:
            inserts.append((lit["start"], "String(localized: "))
            inserts.append((lit["end"], ")"))
            report.append(("fmt", lit["line"], "", lit["body"][:70]))
        else:
            inserts.append((lit["start"], "L("))
            inserts.append((lit["end"], ")"))
            report.append(("L", lit["line"], "", lit["body"][:70]))
    if write and inserts:
        # closing parentheses before opening ones at the same offset; later offsets first
        for offset, piece in sorted(inserts, key=lambda p: (p[0], p[1] != ")"), reverse=True):
            text = text[:offset] + piece + text[offset:]
        open(path, "w", encoding="utf-8").write(text)
    return report


def main():
    write = "--write" in sys.argv
    only = None
    if "--only" in sys.argv:
        only = os.path.join(ROOT, sys.argv[sys.argv.index("--only") + 1])
    skip = [os.path.join(ROOT, p) for a, p in zip(sys.argv, sys.argv[1:]) if a == "--skip"]
    extracted = extracted_locations()
    if not extracted:
        sys.exit("no *.stringsdata found: run ./build.sh build first")
    total = {"L": 0, "fmt": 0, "skip": 0}
    for path in sorted(glob.glob(os.path.join(ROOT, "BusyPeasy", "**", "*.swift"), recursive=True)):
        if only and not path.startswith(only):
            continue
        if any(path.startswith(s) for s in skip):
            continue
        if path.endswith("Localization.swift"):
            continue
        report = process(path, extracted, write)
        for kind, line, reason, body in report:
            total[kind] += 1
            if kind == "skip" or "--verbose" in sys.argv:
                print(f"{kind:4} {os.path.relpath(path, ROOT)}:{line} {reason} {body}")
    print(f"wrapped with L(): {total['L']}, with String(localized:): {total['fmt']}, left alone: {total['skip']}" + ("" if write else "  (dry run)"))


if __name__ == "__main__":
    main()
