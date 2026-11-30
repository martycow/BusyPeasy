from lib import *  # noqa: F401,F403

CAT = "Mac"
BLACK = "#000000"


def widgets():
    out = []
    level = "{{sys.battery|ramp:inv}}"

    out.append(widget(
        "sys.battery", "Батарея Mac", CAT, "Заряд батареи. Молния — идёт зарядка. Предупредит, когда останется мало.", "battery.75percent",
        third=[I("battery", 8, 0, c=GRAY), B("{{sys.battery}}", 9, 2, 4, 3, level, over=True), T("{{sys.battery}}%", 12, 9, a="center")],
        half=[I("battery", 1, 0, c=GRAY), B("{{sys.battery}}", 2, 2, 4, 3, level, over=True), I("bolt", 9, 0, vis="{{sys.charging}} == 1"),
              T("{{sys.battery}}%", 35, 1, a="right"), B("{{sys.battery}}", 1, 10, 34, 4, level)],
        full=[I("battery", 1, 4, c=GRAY), B("{{sys.battery}}", 2, 6, 4, 3, level, over=True), T("{{sys.battery}}%", 11, 3, "large", level),
              I("bolt", 40, 4, vis="{{sys.charging}} == 1"), B("{{sys.battery}}", 48, 6, 23, 4, level)],
        alerts=[alert("{{sys.hasBattery}} == 1 && {{sys.charging}} == 0 && {{sys.battery}} < 15", "beep3", RED, 900)], refresh=10))

    out.append(widget(
        "sys.disk", "Диск", CAT, "Сколько места занято на диске и сколько свободно.", "internaldrive",
        third=[I("disk", 0, 0, c=PURPLE), T("{{sys.disk}}%", 24, 1, "tiny", a="right"), B("{{sys.disk}}", 1, 11, 22, 3, "{{sys.disk|ramp}}")],
        half=[I("disk", 1, 0, c=PURPLE), T("{{sys.disk}}%", 35, 0, a="right"), B("{{sys.disk}}", 1, 11, 34, 3, "{{sys.disk|ramp}}")],
        full=[I("disk", 1, 0, c=PURPLE), T("Диск", 10, 0, c=GRAY), T("{{sys.diskFree}}ГБ", 71, 0, a="right"), B("{{sys.disk}}", 1, 11, 70, 3, "{{sys.disk|ramp}}")],
        alerts=[alert("{{sys.disk}} > 95", "beep2", RED, 21600)], refresh=30))

    out.append(widget(
        "sys.dash", "Процессор и память", CAT, "Две шкалы рядом: загрузка процессора и занятая память.", "gauge.with.dots.needle.50percent",
        third=[B("{{sys.cpu}}", 4, 0, 6, 9, "{{sys.cpu|ramp}}", style="v"), B("{{sys.mem}}", 14, 0, 6, 9, "{{sys.mem|ramp}}", style="v"),
               T("C", 6, 11, "tiny", GRAY), T("M", 16, 11, "tiny", GRAY)],
        half=[T("CPU", 0, 1, "tiny", GRAY), B("{{sys.cpu}}", 13, 2, 23, 3, "{{sys.cpu|ramp}}"),
              T("RAM", 0, 9, "tiny", GRAY), B("{{sys.mem}}", 13, 10, 23, 3, "{{sys.mem|ramp}}")],
        full=[T("CPU", 1, 1, "tiny", GRAY), T("{{sys.cpu}}%", 34, 1, "tiny", a="right"), B("{{sys.cpu}}", 1, 9, 33, 4, "{{sys.cpu|ramp}}"),
              T("RAM", 38, 1, "tiny", GRAY), T("{{sys.mem}}%", 71, 1, "tiny", a="right"), B("{{sys.mem}}", 38, 9, 33, 4, "{{sys.mem|ramp}}")],
        refresh=1))

    out.append(widget(
        "sys.uptime", "Время работы Mac", CAT, "Сколько Mac работает без перезагрузки.", "power",
        third=[I("power", 8, 0, c=GREEN), T("{{sys.uptime}}", 0, 9, w=24, a="center", scroll=True)],
        half=[I("power", 1, 0, c=GREEN), T("UPTIME", 36, 1, "tiny", GRAY, "right"), T("{{sys.uptime}}", 0, 9, w=36, a="center")],
        full=[I("power", 2, 4, c=GREEN), T("Работает", 12, 1, c=GRAY), T("{{sys.uptime}}", 12, 9)],
        refresh=30))

    out.append(widget(
        "top.app", "Кто грузит процессор", CAT, "Программы, которые сейчас нагружают процессор сильнее всех.", "flame",
        third=[T("{{top.name}}", 0, 1, w=24, scroll=True), T("{{top.cpu}}%", 12, 9, c="{{top.color}}", a="center")],
        half=[T("{{top.name}}", 0, 1, w=36, scroll=True), I("cpu", 0, 9, c="{{top.color}}"), T("{{top.cpu}}%", 35, 9, c="{{top.color}}", a="right")],
        full=[T("{{top.name}}", 1, 1, w=48, scroll=True), T("{{top.cpu}}%", 71, 1, c="{{top.color}}", a="right"),
              T("{{top.name2}}", 1, 9, c=GRAY, w=48, scroll=True), T("{{top.cpu2}}%", 71, 9, c=GRAY, a="right")],
        refresh=5))

    out.append(widget(
        "mac.app", "Активная программа", CAT, "Название программы, которая сейчас на переднем плане.", "macwindow",
        third=[T("{{mac.app}}", 0, 5, c="{{param.color}}", w=24, a="center", scroll=True)],
        half=[T("{{mac.app}}", 0, 4, "normal", "{{param.color}}", "center", w=36, scroll=True)],
        full=[I("app", 2, 5, c=CYAN), T("{{mac.app}}", 12, 4, "normal", "{{param.color}}", w=60, scroll=True)],
        params=[color_param()], refresh=1))

    out.append(widget(
        "mac.layout", "Раскладка клавиатуры", CAT, "Язык ввода крупно, свой цвет у каждого языка. Полоска — включён Caps Lock.", "keyboard",
        third=[T("{{mac.layout}}", 12, 2, "large", "{{mac.layoutColor}}", "center"), R(2, 14, 20, 2, ORANGE, vis="{{mac.caps}} == 1")],
        half=[T("{{mac.layout}}", 18, 2, "large", "{{mac.layoutColor}}", "center"), R(2, 14, 32, 2, ORANGE, vis="{{mac.caps}} == 1")],
        full=[I("keyboard", 2, 4, c=GRAY), T("{{mac.layout}}", 14, 3, "large", "{{mac.layoutColor}}"),
              T("{{mac.layoutName|trunc:8}}", 71, 1, c=GRAY, a="right"), T("CAPS", 71, 9, c=ORANGE, a="right", vis="{{mac.caps}} == 1")],
        refresh=0.5))

    on, off = "{{mac.onAir}} == 1", "{{mac.onAir}} == 0"
    out.append(widget(
        "mac.onair", "Микрофон и камера", CAT, "Красная табличка, пока какая-нибудь программа слушает микрофон или снимает камерой.", "mic.badge.xmark",
        third=[R(0, 0, 24, 16, RED, radius=3, vis=on), I("mic", 9, 4, c=WHITE, vis=on), I("mic", 9, 4, c=GRAY, vis=off)],
        half=[R(0, 0, 36, 16, RED, radius=3, vis=on), T("ЭФИР", 18, 4, "normal", WHITE, "center", vis=on), I("mic", 15, 4, c=GRAY, vis=off)],
        full=[R(0, 0, 72, 16, RED, radius=3, vis=on), I("mic", 4, 4, c=WHITE, vis="{{mac.mic}} == 1"), I("camera", 61, 4, c=WHITE, vis="{{mac.camera}} == 1"),
              T("В ЭФИРЕ", 36, 4, "normal", WHITE, "center", vis=on), T("Не в эфире", 36, 4, "normal", GRAY, "center", vis=off)],
        alerts=[alert(on, None, RED, 120)], refresh=1))

    hot = "{{sys.thermal}} != норма"
    cool = "{{sys.thermal}} == норма"
    out.append(widget(
        "sys.thermal", "Нагрев Mac", CAT, "Как сильно нагрелся Mac: норма, тепло, горячо или перегрев.", "thermometer.high",
        third=[I("thermo", 10, 0), T("{{sys.thermal|upper|trunc:6}}", 12, 10, "tiny", GREEN, "center", vis=cool),
               T("{{sys.thermal|upper|trunc:6}}", 12, 10, "tiny", ORANGE, "center", vis=hot)],
        half=[I("thermo", 16, 0), T("{{sys.thermal|upper}}", 18, 10, "tiny", GREEN, "center", vis=cool),
              T("{{sys.thermal|upper}}", 18, 10, "tiny", ORANGE, "center", vis=hot)],
        full=[I("thermo", 3, 4), T("{{sys.thermal|cap}}", 12, 4, "normal", GREEN, vis=cool), T("{{sys.thermal|cap}}", 12, 4, "normal", ORANGE, vis=hot)],
        alerts=[alert("{{sys.thermal}} == перегрев", "beep3", RED, 900)], refresh=5))

    here, away = "{{mac.away}} == 0", "{{mac.away}} == 1"
    out.append(widget(
        "mac.idle", "На месте или отошёл", CAT, "Показывает, что вы за компьютером, или сколько времени вас нет.", "figure.walk",
        third=[I("user", 8, 0, c=GREEN, vis=here), T("ТУТ", 12, 9, c=GREEN, a="center", vis=here),
               T("НЕТ", 12, 1, c=ORANGE, a="center", vis=away), T("{{mac.idleText}}", 0, 9, w=24, a="center", scroll=True, vis=away)],
        half=[I("user", 14, 0, c=GREEN, vis=here), T("ТУТ", 18, 9, c=GREEN, a="center", vis=here),
              T("НЕТ", 18, 0, c=ORANGE, a="center", vis=away), T("{{mac.idleText}}", 18, 8, "normal", a="center", vis=away)],
        full=[I("user", 3, 4, c=GREEN, vis=here), T("На месте", 14, 4, "normal", GREEN, vis=here),
              I("zzz", 2, 5, c=GRAY, vis=away), T("Нет {{mac.idleText}}", 12, 4, "normal", ORANGE, vis=away)],
        refresh=5))

    return out
