#!/usr/bin/env python3
"""Writes the built-in widgets (BusyPeasy/Resources/Presets/Widgets/*.json) and adds icons to Presets/icons.json.

    python3 tools/presets/make.py          write the files and check every layout
    python3 tools/presets/make.py --check  only check, write nothing

`00-core.json` is written by hand and is not touched. The check fails (exit 1) when a text is clipped, a layer leaves
the widget, two layers collide, or a template uses a value no source gives.
"""
import importlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from icons import ICONS  # noqa: E402

PRESETS = os.path.join(lib.ROOT, "BusyPeasy", "Resources", "Presets")
FILES = [
    ("10-time.json", "cat_time"),
    ("20-weather.json", "cat_weather"),
    ("30-mac.json", "cat_mac"),
    ("40-net.json", "cat_net"),
    ("50-music.json", "cat_music"),
    ("55-sound.json", "cat_sound"),
    ("60-calendar.json", "cat_calendar"),
    ("65-finance.json", "cat_finance"),
    ("70-busy.json", "cat_busy"),
    ("75-lights.json", "cat_lights"),
    ("80-text.json", "cat_text"),
    ("90-fun.json", "cat_fun"),
]


def merged_icons():
    path = os.path.join(PRESETS, "icons.json")
    icons = json.load(open(path, encoding="utf-8"))
    for name, rows in ICONS.items():
        if name not in icons:  # the existing names keep their pictures
            icons[name] = {"rows": rows}
    return path, icons


def write_icons(path, icons):
    lines = ["  %s: %s" % (json.dumps(name), json.dumps(icon, ensure_ascii=False)) for name, icon in icons.items()]
    with open(path, "w", encoding="utf-8") as f:
        f.write("{\n" + ",\n".join(lines) + "\n}\n")
    json.load(open(path, encoding="utf-8"))


def strip(widgets):
    """Removes the generator's own marks from layers."""
    for w in widgets:
        for layers in w["layouts"].values():
            for layer in layers:
                layer.pop("over", None)
    return widgets


def main():
    only_check = "--check" in sys.argv
    icon_path, icons = merged_icons()
    samples = lib.load_samples()
    core = json.load(open(os.path.join(PRESETS, "Widgets", "00-core.json"), encoding="utf-8"))
    everything = list(core)
    problems = []
    counts = {}
    outputs = []
    for filename, module in FILES:
        try:
            mod = importlib.import_module(module)
        except ModuleNotFoundError:
            continue
        widgets = mod.widgets()
        problems += lib.check(widgets, icons, samples)
        everything += widgets
        outputs.append((filename, widgets))
    ids = [w["id"] for w in everything]
    for i in sorted(set(ids)):
        if ids.count(i) > 1:
            problems.append("id %s встречается %d раза" % (i, ids.count(i)))
    for w in everything:
        counts[w["category"]] = counts.get(w["category"], 0) + 1
    if not only_check:
        write_icons(icon_path, icons)
        for filename, widgets in outputs:
            lib.dump_widgets(os.path.join(PRESETS, "Widgets", filename), strip(widgets))
    print("Виджетов: %d. Значков: %d." % (len(everything), len(icons)))
    print(", ".join("%s %d" % kv for kv in counts.items()))
    for p in problems:
        print("  ! " + p)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
