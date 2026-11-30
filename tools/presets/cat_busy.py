from lib import *  # noqa: F401,F403

CAT = "BUSY"
BLACK = "#000000"
BC = "{{busy.color}}"


def widgets():
    out = []
    on, off = "{{busy.on}} == 1", "{{busy.on}} == 0"
    short, long = "{{busy.on}} == 1 && {{busy.leftMin}} < 60", "{{busy.on}} == 1 && {{busy.leftMin}} >= 60"

    out.append(widget(
        "busy.timer", "Таймер BUSY", CAT, "Сколько осталось до конца интервала. Цвет показывает работу, отдых или паузу.", "timer",
        third=[T("{{busy.left}}", 12, 2, "tiny", BC, "center", vis=short), T("{{busy.leftMin}}", 12, 1, "normal", BC, "center", vis=long),
               B("{{busy.percent}}", 2, 11, 20, 3, BC, vis=on), I("check", 8, 4, vis=off)],
        half=[T("{{busy.left}}", 18, 2, "large", BC, "center", vis=short), T("{{busy.leftMin}}", 18, 2, "large", BC, "center", vis=long),
              B("{{busy.percent}}", 0, 15, 36, 1, BC, vis=on), I("check", 14, 4, vis=off)],
        full=[T("{{busy.left}}", 36, 2, "huge", BC, "center", vis=on), B("{{busy.percent}}", 0, 15, 72, 1, BC, vis=on),
              T("Свободен", 36, 4, "normal", GREEN, "center", vis=off)],
        alerts=[alert("{{busy.on}} == 1 && {{busy.leftMin}} <= 1", "ding", ORANGE, 300)], refresh=0.5))

    out.append(widget(
        "busy.status", "Статус BUSY", CAT, "Цветная табличка: свободен, занят, отдых или пауза.", "rectangle.fill",
        third=[R(2, 2, 20, 12, BC, radius=6)],
        half=[R(0, 0, 36, 16, BC, radius=3), T("{{busy.phase|upper}}", 18, 5, "tiny", BLACK, "center")],
        full=[R(0, 0, 72, 16, BC, radius=3), T("{{busy.phase|upper}}", 36, 4, "normal", BLACK, "center")],
        refresh=1))

    out.append(widget(
        "busy.progress", "Прогресс интервала", CAT, "Какая часть рабочего интервала или отдыха уже прошла.", "chart.bar.fill",
        third=[T("{{busy.percent}}%", 12, 1, a="center"), B("{{busy.percent}}", 1, 10, 22, 4, BC)],
        half=[I("tomato", 1, 0), T("{{busy.percent}}%", 35, 1, a="right"), B("{{busy.percent}}", 1, 10, 34, 4, BC)],
        full=[I("tomato", 1, 0), T("{{busy.phase|cap}}", 11, 1, c=BC), T("{{busy.percent}}%", 71, 1, a="right"), B("{{busy.percent}}", 1, 10, 70, 4, BC)],
        refresh=1))

    out.append(widget(
        "busy.pomodoro", "Помидор", CAT, "Номер рабочего интервала и сколько до его конца.", "leaf",
        third=[I("tomato", 8, 0), T("{{busy.left}}", 12, 10, "tiny", BC, "center", vis=short), T("{{busy.leftMin}}м", 12, 9, c=BC, a="center", vis=long)],
        half=[I("tomato", 0, 4), T("{{busy.left}}", 36, 5, c=BC, a="right", vis=short), T("{{busy.leftMin}}м", 36, 5, c=BC, a="right", vis=long)],
        full=[I("tomato", 2, 4), T("Интервал {{busy.interval}}", 13, 1, c=GRAY), T("{{busy.left}}", 13, 9, c=BC, vis=on), T("не идёт", 13, 9, c=GREEN, vis=off)],
        refresh=0.5))

    level = "{{busy.battery|ramp:inv}}"
    out.append(widget(
        "busy.battery", "Батарея BUSY Bar", CAT, "Заряд батареи самого BUSY Bar. Предупредит, когда останется мало.", "battery.50percent",
        third=[I("battery", 8, 0, c=GRAY), B("{{busy.battery}}", 9, 2, 4, 3, level, over=True), T("{{busy.battery}}%", 12, 9, a="center")],
        half=[I("battery", 1, 0, c=GRAY), B("{{busy.battery}}", 2, 2, 4, 3, level, over=True), T("{{busy.battery}}%", 35, 1, a="right"),
              B("{{busy.battery}}", 1, 10, 34, 4, level)],
        full=[I("battery", 1, 4, c=GRAY), B("{{busy.battery}}", 2, 6, 4, 3, level, over=True), T("BAR", 11, 1, "tiny", GRAY),
              T("{{busy.battery}}%", 11, 8, "normal", level), B("{{busy.battery}}", 42, 6, 29, 4, level)],
        alerts=[alert("{{busy.battery}} < 15 && {{busy.battery}} > 0", "beep2", RED, 1800)], refresh=30))

    return out
