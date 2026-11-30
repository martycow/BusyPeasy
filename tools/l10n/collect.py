#!/usr/bin/env python3
"""Lists every text the app can show, and says which ones have no English translation yet.

    python3 -I tools/l10n/collect.py            counts, and the missing keys into build/l10n-missing.json
    python3 -I tools/l10n/collect.py --all      every key into build/l10n-keys.json

Sources of keys: what the compiler extracted (*.stringsdata of a Debug build: SwiftUI literals and
String(localized:)), L("…") calls in the Swift code, and the Russian texts of the built-in widgets.
Translations live in tools/l10n/en/*.json ({"русский": "English"}); make.py turns them into the app's table.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CYRILLIC = re.compile("[А-Яа-яЁё]")


def unescape(body):
    """A Swift literal's text (without the quotes) as the string it stands for."""
    out, i = [], 0
    while i < len(body):
        ch = body[i]
        if ch == "\\" and i + 1 < len(body):
            nxt = body[i + 1]
            if nxt == "n": out.append("\n"); i += 2; continue
            if nxt == "t": out.append("\t"); i += 2; continue
            if nxt in "\"'\\": out.append(nxt); i += 2; continue
            if nxt == "u":
                m = re.match(r"\\u\{([0-9A-Fa-f]+)\}", body[i:])
                if m: out.append(chr(int(m.group(1), 16))); i += len(m.group(0)); continue
        out.append(ch)
        i += 1
    return "".join(out)


def code_keys():
    keys = {}
    pattern = os.path.join(ROOT, "build", "DerivedData", "Build", "Intermediates.noindex", "BusyPeasy.build", "Debug",
                           "BusyPeasy.build", "Objects-normal", "arm64", "*.stringsdata")
    for path in glob.glob(pattern):
        data = json.load(open(path, encoding="utf-8"))
        name = os.path.basename(data.get("source", path))
        for table, entries in data.get("tables", {}).items():
            if table != "Localizable":
                continue
            for e in entries:
                if CYRILLIC.search(e["key"]):
                    keys.setdefault(e["key"], name)
    call = re.compile(r'\bL\("((?:[^"\\]|\\.)*)"\)')
    for path in glob.glob(os.path.join(ROOT, "BusyPeasy", "**", "*.swift"), recursive=True):
        text = open(path, encoding="utf-8").read()
        for m in call.finditer(text):
            key = unescape(m.group(1))
            if CYRILLIC.search(key):
                keys.setdefault(key, os.path.basename(path))
        # multi-line literals in L("""…""")
        for m in re.finditer(r'\bL\("""\n(.*?)\n\s*"""\)', text, re.S):
            lines = m.group(1).split("\n")
            indent = min((len(l) - len(l.lstrip()) for l in lines if l.strip()), default=0)
            key = unescape("\n".join(l[indent:] for l in lines))
            keys.setdefault(key, os.path.basename(path))
    return keys


def preset_keys():
    keys = {}
    folder = os.path.join(ROOT, "BusyPeasy", "Resources", "Presets", "Widgets")
    for path in sorted(glob.glob(os.path.join(folder, "*.json"))):
        data = json.load(open(path, encoding="utf-8"))
        widgets = data if isinstance(data, list) else [data]
        name = os.path.basename(path)

        def add(value):
            if isinstance(value, str) and CYRILLIC.search(value):
                keys.setdefault(value, name)

        for w in widgets:
            add(w.get("name")); add(w.get("category")); add(w.get("summary"))
            for p in w.get("params", []):
                add(p.get("label")); add(p.get("value"))
                for o in p.get("options") or []:
                    add(o)
            for layers in (w.get("layouts") or {}).values():
                for layer in layers:
                    for field in ("text", "visibleIf", "value", "icon", "color", "color2"):
                        add(layer.get(field))
            for alert in w.get("alerts") or []:
                add(alert.get("when"))
    return keys


def translations():
    out = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "tools", "l10n", "en", "*.json"))):
        out.update(json.load(open(path, encoding="utf-8")))
    return out


def main():
    code, presets = code_keys(), preset_keys()
    keys = dict(presets)
    keys.update(code)
    done = translations()
    missing = {k: v for k, v in keys.items() if k not in done}
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    by_file = {}
    for k, v in missing.items():
        by_file.setdefault(v, []).append(k)
    json.dump(by_file, open(os.path.join(ROOT, "build", "l10n-missing.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1, sort_keys=True)
    if "--all" in sys.argv:
        json.dump(sorted(keys), open(os.path.join(ROOT, "build", "l10n-keys.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    unused = [k for k in done if k not in keys]
    print(f"texts: {len(keys)} (code {len(code)}, widgets {len(presets)}), translated: {len(keys) - len(missing)}, missing: {len(missing)}, unused translations: {len(unused)}")
    if missing:
        chars = sum(len(k) for k in missing)
        print(f"missing by file ({chars} characters):")
        for name, items in sorted(by_file.items(), key=lambda p: -len(p[1])):
            print(f"  {len(items):4}  {name}")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
