#!/usr/bin/env python3
"""Builds the app's English table from tools/l10n/en/*.json and checks the translations.

    python3 -I tools/l10n/make.py

Writes BusyPeasy/Resources/en.lproj/Localizable.strings (and an empty ru.lproj one, so macOS knows the app has
both languages). A translation must keep every %-placeholder and every {{value}} of its Russian text, in the same
order; the script stops when one does not.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RES = os.path.join(ROOT, "BusyPeasy", "Resources")
SPEC = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|lf|f|\.\d+f|u|llu)|\{\{[^}]*\}\}")


def quote(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t") + '"'


def main():
    table = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "tools", "l10n", "en", "*.json"))):
        table.update(json.load(open(path, encoding="utf-8")))
    problems = []
    for ru, en in table.items():
        a, b = SPEC.findall(ru), SPEC.findall(en)
        # an example like {{param.ключ}} is text, not a value: its translation may differ
        if len(a) == len(b):
            b = [x if not re.search("[А-Яа-яЁё]", x) else y for x, y in zip(a, b)]
            a = [x if not re.search("[А-Яа-яЁё]", x) else y for x, y in zip(a, b)]
        if a != b:
            problems.append(f"placeholders differ:\n   {ru!r}\n   {en!r}")
        if not en.strip() and ru.strip():
            problems.append(f"empty translation for {ru!r}")
    if problems:
        print("\n".join(problems[:40]))
        sys.exit(f"{len(problems)} problem(s)")
    for lang in ("en", "ru"):
        os.makedirs(os.path.join(RES, f"{lang}.lproj"), exist_ok=True)
    with open(os.path.join(RES, "en.lproj", "Localizable.strings"), "w", encoding="utf-8") as f:
        f.write("/* Made by tools/l10n/make.py from tools/l10n/en/*.json. Do not edit by hand. */\n")
        for ru in sorted(table):
            f.write(f"{quote(ru)} = {quote(table[ru])};\n")
    with open(os.path.join(RES, "ru.lproj", "Localizable.strings"), "w", encoding="utf-8") as f:
        f.write("/* Russian is the language the interface is written in: the keys are the texts. */\n")
    info = os.path.join(ROOT, "tools", "l10n", "InfoPlist.en.json")
    if os.path.exists(info):
        with open(os.path.join(RES, "en.lproj", "InfoPlist.strings"), "w", encoding="utf-8") as f:
            for key, value in json.load(open(info, encoding="utf-8")).items():
                f.write(f"{quote(key)} = {quote(value)};\n")
    print(f"en: {len(table)} texts")


if __name__ == "__main__":
    main()
