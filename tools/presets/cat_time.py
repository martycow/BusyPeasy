from lib import *  # noqa: F401,F403

CAT = "Время"
COLOR = "{{param.color}}"
ACCENT = "{{param.accent}}"
TZ = P("tz", "Часовой пояс (пусто — местный)", "")


def progress(id, name, summary, symbol, label, short, key, icon, color):
    """A share of the day, week, month or year that has passed."""
    value = "{{%s}}" % key
    return widget(
        id, name, CAT, summary, symbol,
        third=[T(short, 12, 1, c=GRAY, a="center"), B(value, 1, 10, 22, 4, COLOR)],
        half=[I(icon, 1, 0, c=COLOR), T(value + "%", 35, 1, a="right"), B(value, 1, 10, 34, 4, COLOR)],
        full=[I(icon, 1, 0, c=COLOR), T(label, 10, 1, c=GRAY), T(value + "%", 71, 1, a="right"), B(value, 1, 10, 70, 4, COLOR)],
        params=[color_param(color)], refresh=30)


def widgets():
    hm = "{{time.HH}}{{time.colon}}{{time.mm}}"
    out = []

    out.append(widget(
        "clock.seconds", "Часы с секундами", CAT, "Часы, минуты и секунды. В малых размерах секунды идут полоской.", "clock.arrow.circlepath",
        third=[T("{{time.HH}}:{{time.mm}}", 12, 2, "tiny", COLOR, "center"), B("{{time.ss}}", 2, 11, 20, 2, ACCENT, max=59)],
        half=[T("{{time.HH}}:{{time.mm}}", 18, 1, "normal", COLOR, "center"), B("{{time.ss}}", 3, 11, 30, 2, ACCENT, max=59)],
        full=[T("{{time.HH}}:{{time.mm}}", 9, 2, "large", COLOR), T("{{time.ss}}", 48, 2, "large", ACCENT),
              B("{{time.ss}}", 9, 14, 53, 1, ACCENT, max=59)],
        params=[color_param(), color_param(ORANGE, "accent", "Цвет секунд"), TZ], refresh=0.5))

    out.append(widget(
        "clock.ampm", "Часы 12-часовые", CAT, "Время в 12-часовом формате с AM и PM.", "clock",
        third=[T("{{time.h}}:{{time.mm}}", 12, 1, "tiny", COLOR, "center"), T("{{time.ampm}}", 12, 9, "tiny", ACCENT, "center")],
        half=[T("{{time.h}}{{time.colon}}{{time.mm}}", 18, 0, "medium", COLOR, "center"), T("{{time.ampm}}", 18, 10, "tiny", ACCENT, "center")],
        full=[T("{{time.h}}{{time.colon}}{{time.mm}}", 52, 3, "huge", COLOR, "right"), T("{{time.ampm}}", 55, 7, "small", ACCENT)],
        params=[color_param(), color_param(ORANGE, "accent", "Цвет AM и PM"), TZ], refresh=0.5))

    out.append(widget(
        "clock.date", "Дата", CAT, "Число крупно, рядом день недели и месяц.", "calendar",
        third=[T("{{time.day}}", 12, 0, "medium", COLOR, "center"), T("{{time.monthName}}", 12, 9, "small", ACCENT, "center")],
        half=[T("{{time.day}}", 1, 3, "large", COLOR), T("{{time.weekday}}", 18, 1, c=ACCENT), T("{{time.monthName}}", 18, 9, c=GRAY)],
        full=[T("{{time.day}}", 0, 3, "large", COLOR), T("{{time.weekdayFull}}", 16, 1, c=ACCENT), T("{{time.monthFull}}", 16, 9, c=GRAY)],
        params=[color_param(), color_param(ORANGE, "accent", "Цвет дня недели"), TZ], refresh=30))

    out.append(widget(
        "clock.world", "Время в другом городе", CAT, "Часы другого часового пояса с подписью.", "globe",
        third=[T("{{param.short}}", 0, 0, c=ACCENT, a="center", w=24), T("{{time.HH}}:{{time.mm}}", 12, 9, "tiny", COLOR, "center")],
        half=[T("{{param.label|trunc:7}}", 0, 0, c=ACCENT, a="center", w=36), T(hm, 18, 8, "medium", COLOR, "center")],
        full=[T("{{param.label|trunc:6}}", 1, 1, c=ACCENT), T("{{time.weekday}} {{time.day}}", 1, 9, c=GRAY), T(hm, 71, 3, "large", COLOR, "right")],
        params=[P("tz", "Часовой пояс", "Europe/London"), P("label", "Подпись", "Лондон"), P("short", "Подпись для 1/3 (до 4 букв)", "LON"),
                color_param(), color_param(CYAN, "accent", "Цвет подписи")], refresh=0.5))

    out.append(progress("time.day", "Прогресс дня", "Сколько процентов суток уже прошло.", "sun.max", "День", "День", "time.dayPercent", "sun", YELLOW))
    out.append(progress("time.week", "Прогресс недели", "Сколько процентов недели уже прошло.", "calendar.day.timeline.left", "Неделя", "Нед", "time.weekPercent", "calendar", GREEN))
    out.append(progress("time.month", "Прогресс месяца", "Сколько процентов месяца уже прошло.", "calendar", "Месяц", "Мес", "time.monthPercent", "moon", CYAN))
    out.append(progress("time.year", "Прогресс года", "Сколько процентов года уже прошло.", "hourglass", "{{time.year}}", "Год", "time.yearPercent", "hourglass", PINK))

    out.append(widget(
        "count.down", "Обратный отсчёт", CAT, "Сколько осталось до вашей даты: дни, часы, минуты.", "timer",
        third=[T("{{count.short}}", 12, 1, c=COLOR, a="center"), B("{{count.percent}}", 2, 10, 20, 4, ACCENT)],
        half=[T("{{count.short}}", 18, 3, "large", COLOR, "center")],
        full=[T("{{param.label}}", 1, 1, c=GRAY, w=35, scroll=True), T("{{count.hours}}:{{count.minutes}}", 1, 9, c=ACCENT),
              T("{{count.short}}", 71, 3, "large", COLOR, "right")],
        params=[P("date", "Дата (2027-01-01 или 2027-01-01 18:30)", ""), P("label", "Подпись (до 7 букв — без прокрутки)", "До даты"),
                color_param(), color_param(ORANGE, "accent", "Второй цвет")],
        alerts=[alert("{{count.done}} == 1", "finish", GREEN, 86400)], refresh=1))

    out.append(widget(
        "count.newyear", "До Нового года", CAT, "Дни до Нового года с ёлкой.", "sparkles",
        third=[I("tree", 8, 0), T("{{count.short}}", 12, 9, c=COLOR, a="center")],
        half=[I("tree", 1, 4), T("{{count.days}}", 35, 3, "large", COLOR, "right")],
        full=[I("tree", 1, 4), T("{{count.days}}", 11, 3, "large", COLOR), T("{{count.daysWord}}", 71, 1, c=GRAY, a="right"),
              T("{{count.hours}}:{{count.minutes}}", 71, 9, c=ACCENT, a="right")],
        params=[color_param(), color_param(GREEN, "accent", "Второй цвет")], refresh=1))

    out.append(widget(
        "work.day", "Рабочий день", CAT, "Сколько осталось до конца рабочего дня и шкала.", "briefcase",
        third=[T("{{work.left}}", 12, 1, a="center"), B("{{work.percent}}", 1, 10, 22, 4, "{{work.color}}")],
        half=[I("flag", 1, 0, c=GRAY), T("{{work.left}}", 35, 1, a="right"), B("{{work.percent}}", 1, 10, 34, 4, "{{work.color}}")],
        full=[T("До конца", 1, 1, c=GRAY), T("{{work.left}}", 71, 1, a="right"), B("{{work.percent}}", 1, 10, 70, 4, "{{work.color}}")],
        params=[P("from", "Начало рабочего дня", "09:00"), P("to", "Конец рабочего дня", "18:00")],
        alerts=[alert("{{work.state}} == отдых", "finish", GREEN, 43200)], refresh=10))

    return out
