#!/usr/bin/env python3
"""Helper for translating in batches.

    python3 -I tools/l10n/batch.py list <from> <count>      print untranslated texts with their numbers
    python3 -I tools/l10n/batch.py take <name> <file>       read "number|English" lines from <file> into tools/l10n/en/<name>.json

Numbers refer to build/l10n-order.json, written by `list` from the current missing texts (so run `take` right after `list`).
In an English line, write a line break as \\n.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import collect  # noqa: E402

ORDER = os.path.join(ROOT, "build", "l10n-order.json")


def main():
    if sys.argv[1] == "list":
        start, count = int(sys.argv[2]), int(sys.argv[3])
        code, presets = collect.code_keys(), collect.preset_keys()
        keys = dict(presets); keys.update(code)
        done = collect.translations()
        missing = sorted(((v, k) for k, v in keys.items() if k not in done))
        order = [k for _, k in missing]
        json.dump(order, open(ORDER, "w", encoding="utf-8"), ensure_ascii=False)
        last = None
        for i in range(start, min(len(order), start + count)):
            name = missing[i][0]
            if name != last:
                print(f"## {name}")
                last = name
            print(f"{i}|" + order[i].replace("\n", "\\n"))
        print(f"# {len(order)} missing in total")
    elif sys.argv[1] == "take":
        name, path = sys.argv[2], sys.argv[3]
        order = json.load(open(ORDER, encoding="utf-8"))
        out_path = os.path.join(ROOT, "tools", "l10n", "en", name + ".json")
        table = json.load(open(out_path, encoding="utf-8")) if os.path.exists(out_path) else {}
        n = 0
        for line in open(path, encoding="utf-8"):
            line = line.rstrip("\n")
            if not line or line.startswith("#") or "|" not in line:
                continue
            number, text = line.split("|", 1)
            table[order[int(number)]] = text.replace("\\n", "\n")
            n += 1
        json.dump(table, open(out_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1, sort_keys=True)
        print(f"{n} lines → {os.path.relpath(out_path, ROOT)} ({len(table)} texts)")


if __name__ == "__main__":
    main()
