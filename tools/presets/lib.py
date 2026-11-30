"""Helpers for writing the built-in widgets: short layer builders, and a check that nothing is clipped or overlaps.

The check uses the sample values from the sources' `TokenInfo` lists, and a second set of "worst case" values
(long words, three-digit numbers), because a layout that fits "-3°" must also fit "-28°".
"""
import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WIDTH = {"third": 24, "half": 36, "full": 72}
CELL = {"tiny": 4, "small": 5, "medium": 5, "normal": 6, "bold": 6, "large": 7, "huge": 9}
CAP = {"tiny": 5, "small": 6, "medium": 7, "normal": 7, "bold": 9, "large": 9, "huge": 10}

# colors
WHITE, GRAY, DIM = "#FFFFFF", "#8E8E93", "#48484A"
RED, ORANGE, YELLOW, GREEN, MINT = "#FF3B30", "#FF9500", "#FFD60A", "#34C759", "#00DCBE"
CYAN, BLUE, PURPLE, PINK, AMBER = "#32C8FF", "#0A84FF", "#BF5AF2", "#FF375F", "#FFB000"


def _layer(kind, x, y, **k):
    out = {"kind": kind, "x": x, "y": y}
    for key, value in k.items():
        if value is None:
            continue
        out[{"vis": "visibleIf", "c": "color", "c2": "color2", "f": "font", "a": "align"}.get(key, key)] = value
    return out


def T(text, x, y, f="small", c=None, a=None, **k):
    """Text. `a`: "center" or "right" (then x is the center or the right edge), `w` + `scroll` for a box."""
    return _layer("text", x, y, text=text, font=f, color=c, align=a, **k)


def I(icon, x, y, c=None, **k):
    return _layer("icon", x, y, icon=icon, color=c, **k)


def R(x, y, w, h, c, style=None, **k):
    return _layer("rect", x, y, w=w, h=h, color=c, style=style, **k)


def B(value, x, y, w, h, c, **k):
    return _layer("bar", x, y, w=w, h=h, value=value, color=c, **k)


def S(series, x, y, w, h, c, style="area", **k):
    return _layer("spark", x, y, w=w, h=h, series=series, color=c, style=style, **k)


def SP(series, x, y, w, h, c, c2=None, radius=2, **k):
    return _layer("spectrum", x, y, w=w, h=h, series=series, color=c, color2=c2, radius=radius, **k)


def P(key, label, value="", kind=None, options=None):
    out = {"key": key, "label": label}
    if kind:
        out["kind"] = kind
    out["value"] = value
    if options:
        out["options"] = options
    return out


def color_param(value=WHITE, key="color", label="Цвет"):
    return P(key, label, value, "color")


def alert(when, sound=None, led=None, cooldown=None):
    out = {"when": when}
    if sound:
        out["sound"] = sound
    if led:
        out["led"] = led
    if cooldown:
        out["cooldown"] = cooldown
    return out


def widget(id, name, category, summary, symbol, third, half, full, params=None, alerts=None, refresh=1):
    out = {"id": id, "name": name, "category": category, "summary": summary, "symbol": symbol, "refresh": refresh}
    if params:
        out["params"] = params
    for layer in third:
        # five letters of the 5-pixel fonts are 25 pixels with the empty last column: let them stand still instead of scrolling
        if layer["kind"] == "text" and layer.get("w") == 24 and layer.get("x") == 0 and layer.get("font", "small") in ("small", "medium"):
            layer["w"] = 25
    out["layouts"] = {"third": third, "half": half, "full": full}
    if alerts:
        out["alerts"] = alerts
    return out


# ---------------------------------------------------------------- writing

def dump_widgets(path, widgets):
    """One widget per block, one layer list per line: easy to read and to diff."""
    lines = ["["]
    for n, w in enumerate(widgets):
        head = {k: v for k, v in w.items() if k not in ("params", "layouts", "alerts")}
        text = "  " + json.dumps(head, ensure_ascii=False)[:-1] + ","
        lines.append(text)
        if w.get("params"):
            lines.append('   "params": ' + json.dumps(w["params"], ensure_ascii=False) + ",")
        lines.append('   "layouts": {')
        sizes = ["third", "half", "full"]
        for i, size in enumerate(sizes):
            lines.append('     "%s": %s%s' % (size, json.dumps(w["layouts"][size], ensure_ascii=False), "," if i < 2 else ""))
        lines.append("   }" + ("," if w.get("alerts") else ""))
        if w.get("alerts"):
            lines.append('   "alerts": ' + json.dumps(w["alerts"], ensure_ascii=False))
        lines[-1] += "}" + ("," if n < len(widgets) - 1 else "")
    lines.append("]")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    json.load(open(path, encoding="utf-8"))  # must stay valid JSON


# ---------------------------------------------------------------- samples

def load_samples():
    """Sample value of every token, read from the Swift sources."""
    samples = {}
    pattern = re.compile(r'TokenInfo\("([^"]+)",\s*"(?:[^"\\]|\\.)*",\s*("(?:[^"\\]|\\.)*"|Tint\.\w+)\)')
    for path in glob.glob(os.path.join(ROOT, "BusyPeasy", "**", "*.swift"), recursive=True):
        for key, raw in pattern.findall(open(path, encoding="utf-8").read()):
            if raw.startswith("Tint."):
                samples.setdefault(key, GREEN)
            else:
                samples.setdefault(key, json.loads(raw))
    return samples


# Long but real values: the widest text each token is expected to give.
STRESS = {
    "weather.temp": "-28", "weather.feels": "-35", "weather.high": "-18", "weather.low": "-29", "weather.text": "Пасмурно",
    "weather.wind": "18", "weather.windDir": "СЗ", "weather.humidity": "100", "weather.pressure": "768", "weather.rain": "100",
    "weather.uv": "11", "weather.city": "Новосибирск", "weather.tomorrowHigh": "-18", "weather.tomorrowLow": "-28",
    "weather.tomorrowText": "Снегопад", "weather.tomorrowRain": "100",
    "air.aqi": "312", "air.text": "Средне", "air.pm25": "135.5", "air.pm10": "212.5",
    "sys.cpu": "100", "sys.mem": "100", "sys.memUsed": "127.4", "sys.memTotal": "128", "sys.disk": "100", "sys.diskFree": "1840",
    "sys.battery": "100", "sys.down": "112.4M", "sys.up": "112.4M", "sys.uptime": "23д 14ч", "sys.load": "12.31",
    "sys.thermal": "перегрев", "sys.host": "MacBook-Pro-Marty", "sys.ip": "192.168.100.123",
    "crypto.short": "60.0K", "crypto.changeText": "-9.9%", "crypto.symbol": "DOGE", "crypto.price": "103512",
    "crypto.high": "104870", "crypto.low": "101319", "crypto.currency": "USD",
    "fx.short": "103.5", "fx.rate": "103.52", "fx.changeText": "-9.9%", "fx.pair": "USD/RUB",
    "stock.short": "4512", "stock.symbol": "SBER.ME", "stock.changeText": "-9.9%", "stock.changeAbs": "-12.96", "stock.price": "4512.54",
    "cal.title": "Квартальное планирование с командой", "cal.inText": "12ч 05м", "cal.day": "сегодня", "cal.today": "12",
    "cal.reminders": "128", "cal.remindersToday": "12", "cal.nowTitle": "Квартальное планирование", "cal.nowLeft": "125",
    "cal.in": "725",
    "net.ping": "1240", "net.pingText": "1240мс", "net.quality": "Нет сети", "net.type": "Сотовая", "net.ip": "255.255.255.255",
    "net.loss": "100",
    "music.title": "Звезда по имени Солнце", "music.artist": "Кино и друзья", "music.line": "Кино — Звезда по имени Солнце",
    "music.position": "12:59", "music.duration": "14:45", "music.left": "12:46", "music.state": "тишина", "music.app": "Spotify",
    "busy.left": "1:24:10", "busy.phase": "свободен", "busy.interval": "12", "busy.battery": "100", "busy.leftMin": "125",
    "busy.percent": "100", "busy.theme": "meditation", "busy.name": "BUSY Bar",
    "lights.on": "12", "lights.total": "12", "lights.brightness": "100",
    "count.days": "365", "count.text": "365:23:59", "count.short": "1284д", "count.daysWord": "дней", "count.percent": "100",
    "count.weeks": "52", "count.since": "1284", "count.clock": "8773:38:12", "count.totalHours": "8773",
    "mac.app": "Final Cut Pro", "mac.volume": "100", "mac.layout": "RU", "mac.layoutName": "Русская — ПК", "mac.idleText": "12ч 05м",
    "mac.output": "AirPods Pro", "mac.apps": "24", "mac.theme": "светлое",
    "top.name": "WindowServer", "top.cpu": "387", "top.name2": "Google Chrome", "top.cpu2": "131", "top.name3": "WindowServer",
    "top.cpu3": "112", "top.memName": "Google Chrome", "top.mem": "38", "top.count": "1612",
    "fun.ball": "Можешь быть уверен", "fun.coin": "Решка", "fun.rps": "Ножницы", "fun.number": "100", "fun.card": "10♥",
    "fun.yesno": "НЕТ", "fun.diceSum": "12", "fun.left": "60",
    "work.left": "10:25", "work.leftText": "10ч 25м", "work.passed": "10:35", "work.percent": "100", "work.untilStart": "14ч 5м",
    "work.state": "работа",
    "time.weekdayFull": "Понедельник", "time.monthFull": "сентября", "time.city": "Los Angeles", "time.zone": "GMT+10",
    "time.dayPercent": "100", "time.weekPercent": "100", "time.monthPercent": "100", "time.yearPercent": "100", "time.h": "12",
    "time.dayOfYear": "365", "time.partOfDay": "вечер", "time.binH": "10111", "time.binM": "111011",
    "sky.moonShort": "Половина", "sky.moonPercent": "100", "sky.dayLength": "17:31", "sky.nextIn": "12ч 41м", "sky.zodiac": "Близнецы",
    "sky.season": "осень", "sky.dayDelta": "-12", "sky.next": "восход", "sky.toFull": "29", "sky.toNew": "29",
    "audio.bpm": "184", "audio.level": "100", "audio.bass": "100", "audio.mid": "100", "audio.treble": "100",
    "http.short": "103.5", "http.value": "нет ответа", "http.ms": "1840", "http.status": "503",
    "rss.feed": "Новости дня", "rss.age": "12ч 05м", "rss.count": "120",
    "quote.tip": "Посмотри в окно", "quote.cheer": "У тебя получится!",
}


# The other state of every on/off value, to check the layers that the samples hide.
OTHER = {
    "mac.onAir": "1", "mac.mic": "1", "mac.camera": "1", "mac.away": "1", "mac.caps": "1", "mac.muted": "1", "mac.dark": "0",
    "mac.volumeIcon": "volume-off", "cal.now": "1", "cal.has": "0", "cal.soon": "1", "cal.ok": "0", "cal.title": "нет доступа",
    "net.online": "0", "net.icon": "wifi-off", "net.level": "0", "busy.on": "0", "busy.isBusy": "0", "busy.isRest": "1", "busy.paused": "1",
    "busy.left": "", "busy.leftMin": "0", "music.playing": "0", "music.active": "0", "music.icon": "pause", "music.title": "", "music.artist": "",
    "music.line": "", "lights.anyOn": "0", "lights.on": "0", "sys.charging": "1", "http.ok": "0", "audio.beat": "0", "audio.on": "0",
    "work.on": "0", "work.state": "отдых", "count.done": "1", "rss.ok": "0", "sky.isDay": "0", "weather.isDay": "0", "time.isNight": "1",
    "time.partOfDay": "ночь", "sys.thermal": "перегрев", "fun.yesno": "НЕТ", "stock.open": "0", "sys.hasBattery": "0",
}


# ---------------------------------------------------------------- template rendering (mirrors Template.swift)

def _number(text):
    try:
        return float(text.replace(",", "."))
    except ValueError:
        return None


def render(template, values, params):
    def replace(match):
        parts = [p.strip() for p in match.group(1).split("|")]
        key = parts[0]
        value = params.get(key[6:], "") if key.startswith("param.") else values.get(key, "")
        for flt in parts[1:]:
            name, _, arg = flt.partition(":")
            n = _number(value)
            if name == "upper":
                value = value.upper()
            elif name == "lower":
                value = value.lower()
            elif name == "cap":
                value = value[:1].upper() + value[1:]
            elif name == "pad":
                value = value.rjust(int(arg or 2), "0")
            elif name == "lpad":
                value = value.rjust(int(arg or 2), " ")
            elif name == "fixed" and n is not None:
                value = "%.*f" % (int(arg or 1), n)
            elif name == "int" and n is not None:
                value = str(int(round(n)))
            elif name == "abs" and n is not None:
                a = abs(n)
                value = str(int(a)) if a == round(a) else "%.1f" % a
            elif name == "sign" and n is not None:
                value = ("+" if n > 0 else "") + value
            elif name == "pct" and n is not None:
                value = str(int(round(n * 100)))
            elif name == "trunc":
                value = value[: int(arg or 8)]
            elif name == "default":
                value = value or arg
            elif name == "ramp":
                value = "#FFFFFF"
        return value

    return re.sub(r"\{\{(.*?)\}\}", replace, template)


def condition(expression, values, params):
    """Mirrors Template.condition."""
    e = expression.strip()
    if not e:
        return True
    if "&&" in e:
        return all(condition(part, values, params) for part in e.split("&&"))
    if "||" in e:
        return any(condition(part, values, params) for part in e.split("||"))
    for op in ("<=", ">=", "==", "!=", "<", ">"):
        depth, i, found = 0, 0, -1
        while i < len(e):
            if e.startswith("{{", i):
                depth += 1; i += 2; continue
            if e.startswith("}}", i):
                depth = max(0, depth - 1); i += 2; continue
            if depth == 0 and e.startswith(op, i):
                if len(op) == 1 and e[i + 1:i + 2] == "=":
                    i += 1; continue
                found = i
                break
            i += 1
        if found < 0:
            continue
        lhs = render(e[:found], values, params).strip()
        rhs = render(e[found + len(op):], values, params).strip()
        a, b = _number(lhs), _number(rhs)
        if a is not None and b is not None:
            return {"<=": a <= b, ">=": a >= b, "==": a == b, "!=": a != b, "<": a < b, ">": a > b}[op]
        return {"==": lhs == rhs, "!=": lhs != rhs}.get(op, False)
    v = render(e, values, params).strip().lower()
    return v not in ("", "0", "false", "no", "off")


def keys_in(template):
    return [m.split("|")[0].strip() for m in re.findall(r"\{\{(.*?)\}\}", template or "")]


# ---------------------------------------------------------------- the check

def _box(layer, size, values, params, icons):
    """Pixels the layer covers: (x0, y0, x1, y1), inclusive; None when it draws nothing or is a background."""
    kind = layer["kind"]
    x, y = layer.get("x", 0), layer.get("y", 0)
    if kind == "text":
        text = render(layer.get("text", ""), values, params)
        if not text:
            return None
        font = layer.get("font", "small")
        tw = len(text) * CELL[font]
        w = layer.get("w")
        if w:
            if tw > w and not layer.get("scroll"):
                return ("clip", "«%s» шире поля %d" % (text, w))
            if tw > w:
                return (x, y, min(x + w, WIDTH[size]) - 1, y + CAP[font] - 1)
            align = layer.get("align", "left")
            x0 = x + {"left": 0, "center": (w - tw) // 2, "right": w - tw}[align]
        else:
            align = layer.get("align", "left")
            x0 = x - {"left": 0, "center": tw // 2, "right": tw}[align]
        return (x0, y, x0 + tw - 2, y + CAP[font] - 1)
    if kind == "icon":
        name = render(layer.get("icon", ""), values, params)
        if name.startswith("sf:"):
            h = layer.get("h", 8)
            return (x, y, x + h - 1, y + h - 1)
        icon = icons.get(name)
        if icon is None:
            return ("clip", "нет значка «%s»" % name)
        rows = icon["rows"]
        cols = [i for row in rows for i, ch in enumerate(row) if ch not in ". "]
        lines = [i for i, row in enumerate(rows) if row.strip(". ")]
        if not cols:
            return None
        width = max(len(r) for r in rows)
        shift = {"left": 0, "center": width // 2, "right": width}[layer.get("align", "left")]
        return (x - shift + min(cols), y + min(lines), x - shift + max(cols), y + max(lines))
    if kind in ("bar", "spark", "spectrum"):
        w, h = layer.get("w", WIDTH[size]), layer.get("h", 2 if kind == "bar" else 8)
        return (x, y, x + w - 1, y + h - 1)
    if kind == "rect":
        w, h = layer.get("w", WIDTH[size]), layer.get("h", 16)
        return ("bg", (x, y, x + w - 1, y + h - 1))
    return None


def check(widgets, icons, samples):
    """Returns a list of problems. Empty = every text stays inside its widget and no two visible things collide."""
    problems = []
    known = set(samples)
    for w in widgets:
        params = {p["key"]: p.get("value", "") for p in w.get("params", [])}
        for size in ("third", "half", "full"):
            layers = w["layouts"].get(size) or []
            if not layers:
                problems.append("%s %s: нет раскладки" % (w["id"], size))
                continue
            states = (("образец", samples), ("длинные значения", {**samples, **STRESS}),
                      ("другое состояние", {**samples, **STRESS, **OTHER}), ("другое состояние, коротко", {**samples, **OTHER}))
            for label, values in states:
                boxes = []
                for i, layer in enumerate(layers):
                    for field in ("text", "color", "color2", "icon", "value", "visibleIf"):
                        for key in keys_in(layer.get(field)):
                            if not key.startswith("param.") and key not in known:
                                problems.append("%s %s: неизвестное значение %s" % (w["id"], size, key))
                            if key.startswith("param.") and key[6:] not in params:
                                problems.append("%s %s: нет настройки %s" % (w["id"], size, key))
                    if layer.get("series") and layer["series"] not in known:
                        problems.append("%s %s: неизвестный ряд %s" % (w["id"], size, layer["series"]))
                    if layer.get("visibleIf") and not condition(layer["visibleIf"], values, params):
                        continue
                    box = _box(layer, size, values, params, icons)
                    if box is None:
                        continue
                    if box[0] == "clip":
                        problems.append("%s %s (%s): слой %d: %s" % (w["id"], size, label, i, box[1]))
                        continue
                    if box[0] == "bg":
                        x0, y0, x1, y1 = box[1]
                        if x0 < 0 or y0 < 0 or x1 >= WIDTH[size] or y1 > 15:
                            problems.append("%s %s: слой %d: прямоугольник выходит за край" % (w["id"], size, i))
                        continue
                    x0, y0, x1, y1 = box
                    if x0 < 0 or y0 < 0 or x1 >= WIDTH[size] or y1 > 15:
                        problems.append("%s %s (%s): слой %d выходит за край: x %d…%d, y %d…%d" % (w["id"], size, label, i, x0, x1, y0, y1))
                    boxes.append((i, layer, box))
                for a in range(len(boxes)):
                    for b in range(a + 1, len(boxes)):
                        ia, la, ba = boxes[a]
                        ib, lb, bb = boxes[b]
                        if la.get("over") or lb.get("over"):
                            continue
                        if ba[0] <= bb[2] and bb[0] <= ba[2] and ba[1] <= bb[3] and bb[1] <= ba[3]:
                            problems.append("%s %s (%s): слои %d и %d накладываются" % (w["id"], size, label, ia, ib))
            for a in w.get("alerts", []):
                for key in keys_in(a["when"]):
                    if not key.startswith("param.") and key not in known:
                        problems.append("%s: неизвестное значение в условии %s" % (w["id"], key))
    # the same problem is often found with both value sets
    seen, out = set(), []
    for p in problems:
        key = re.sub(r" \([^)]*\)", "", p)
        if key not in seen:
            seen.add(key)
            out.append(p)
    return out
