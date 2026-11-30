from lib import *  # noqa: F401,F403

CAT = "Календарь"
BLACK = "#000000"
PAPER = "#C8C8C8"


def widgets():
    out = []
    has, none = "{{cal.has}} == 1", "{{cal.has}} == 0"
    cc = "{{cal.color}}"

    out.append(widget(
        "cal.next", "Ближайшее событие", CAT, "Название и время следующего события из календаря. За 5 минут подаст сигнал.", "calendar.badge.clock",
        third=[T("{{cal.time}}", 12, 1, "tiny", cc, "center", vis=has), T("{{cal.title}}", 0, 9, w=24, scroll=True, vis=has), I("calendar", 8, 4, vis=none)],
        half=[T("{{cal.title}}", 0, 0, "normal", w=36, scroll=True, vis=has), T("{{cal.time}}", 18, 9, c=cc, a="center", vis=has),
              I("calendar", 15, 4, vis=none)],
        full=[R(0, 1, 2, 14, cc, vis=has), T("{{cal.title}}", 4, 0, "normal", w=68, scroll=True, vis=has), T("{{cal.time}}", 4, 9, c=cc, vis=has),
              T("{{cal.inText}}", 71, 9, c=GRAY, a="right", vis=has), T("Нет событий", 36, 4, "normal", GRAY, "center", vis=none)],
        alerts=[alert("{{cal.has}} == 1 && {{cal.in}} <= 5 && {{cal.now}} == 0", "dingdong", ORANGE, 900)], refresh=5))

    soon, later = "{{cal.has}} == 1 && {{cal.soon}} == 1", "{{cal.has}} == 1 && {{cal.soon}} == 0"
    out.append(widget(
        "cal.in", "Сколько до события", CAT, "Крупно: через сколько начнётся следующее событие. Становится оранжевым за 15 минут.", "hourglass",
        third=[T("{{cal.inText}}", 0, 4, "normal", WHITE, "center", w=24, scroll=True, vis=later),
               T("{{cal.inText}}", 0, 4, "normal", ORANGE, "center", w=24, scroll=True, vis=soon), I("calendar", 8, 4, vis=none)],
        half=[T("{{cal.inText}}", 0, 4, "normal", WHITE, "center", w=36, scroll=True, vis=later), T("{{cal.inText}}", 0, 4, "normal", ORANGE, "center", w=36, scroll=True, vis=soon),
              I("calendar", 15, 4, vis=none)],
        full=[T("{{cal.inText}}", 36, 3, "huge", WHITE, "center", vis=later), T("{{cal.inText}}", 36, 3, "huge", ORANGE, "center", vis=soon),
              T("Событий нет", 36, 4, "normal", GRAY, "center", vis=none)],
        alerts=[alert("{{cal.has}} == 1 && {{cal.in}} <= 1 && {{cal.now}} == 0", "ding", ORANGE, 600)], refresh=5))

    now, free = "{{cal.now}} == 1", "{{cal.now}} == 0"
    out.append(widget(
        "cal.now", "Идёт встреча", CAT, "Пока идёт событие — его название и сколько минут осталось. Иначе — «Свободно».", "person.2.wave.2",
        third=[T("{{cal.nowLeft}}", 12, 1, "normal", RED, "center", vis=now), B("{{cal.nowPercent}}", 2, 11, 20, 3, RED, vis=now), I("check", 8, 4, vis=free)],
        half=[T("{{cal.nowTitle}}", 0, 0, "normal", w=36, scroll=True, vis=now), B("{{cal.nowPercent}}", 1, 11, 34, 3, RED, vis=now), I("check", 14, 4, vis=free)],
        full=[T("{{cal.nowTitle}}", 1, 0, "normal", w=70, scroll=True, vis=now), B("{{cal.nowPercent}}", 1, 11, 44, 3, RED, vis=now),
              T("{{cal.nowLeft}}м", 71, 9, c=RED, a="right", vis=now), I("check", 3, 4, vis=free), T("Свободно", 14, 4, "normal", GREEN, vis=free)],
        refresh=5))

    out.append(widget(
        "cal.today", "События сегодня", CAT, "Сколько событий ещё будет сегодня и во сколько ближайшее.", "list.bullet.rectangle",
        third=[I("calendar", 8, 0), T("{{cal.today}}", 12, 9, a="center")],
        half=[I("calendar", 1, 4), T("{{cal.today}}", 35, 3, "large", a="right")],
        full=[I("calendar", 1, 4), T("{{cal.today}}", 11, 3, "large"), T("Сегодня", 71, 1, c=GRAY, a="right"), T("{{cal.time}}", 71, 9, c=cc, a="right", vis=has)],
        refresh=30))

    out.append(widget(
        "cal.reminders", "Напоминания", CAT, "Сколько дел не сделано в «Напоминаниях», отдельно — на сегодня.", "checklist",
        third=[I("bell", 8, 0), T("{{cal.reminders}}", 12, 9, a="center")],
        half=[I("bell", 1, 4), T("{{cal.reminders}}", 35, 3, "large", a="right")],
        full=[I("bell", 1, 4), T("{{cal.reminders}}", 11, 3, "large"), T("сегодня", 71, 1, c=GRAY, a="right"),
              T("{{cal.remindersToday}}", 71, 9, c=ORANGE, a="right")],
        params=[P("reminders", "Читать напоминания", "1", "toggle")], refresh=30))

    def tile(x):
        return [R(x, 0, 16, 5, RED), T("{{time.weekday|upper}}", x + 8, 0, "tiny", WHITE, "center"), R(x, 5, 16, 11, PAPER),
                T("{{time.day}}", x + 8, 7, "medium", BLACK, "center")]

    out.append(widget(
        "cal.tile", "Листок календаря", CAT, "Сегодняшнее число как листок отрывного календаря.", "calendar",
        third=tile(4),
        half=tile(1) + [T("{{time.monthName}}", 20, 5, c=GRAY)],
        full=tile(0) + [T("{{time.weekdayFull}}", 17, 1), T("{{time.monthFull}}", 17, 9, c=GRAY)],
        refresh=30))

    return out
