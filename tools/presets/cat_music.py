from lib import *  # noqa: F401,F403

CAT = "Музыка"


def widgets():
    out = []
    active, silent = "{{music.active}} == 1", "{{music.active}} == 0"
    playing, paused = "{{music.playing}} == 1", "{{music.playing}} == 0"

    out.append(widget(
        "music.now", "Сейчас играет", CAT, "Название и исполнитель из «Музыки» или Spotify, внизу — сколько трека прошло.", "music.note",
        third=[I("{{music.icon}}", 8, 0, c=GREEN, vis=active), T("{{music.title}}", 0, 9, w=24, scroll=True, vis=active), I("note", 9, 4, c=DIM, vis=silent)],
        half=[T("{{music.title}}", 0, 0, "normal", w=36, scroll=True, vis=active), T("{{music.artist}}", 0, 9, c=GRAY, w=36, scroll=True, vis=active),
              B("{{music.percent}}", 0, 15, 36, 1, GREEN, vis=active, over=True), I("note", 15, 4, c=DIM, vis=silent)],
        full=[I("{{music.icon}}", 1, 1, c=GREEN, vis=active), T("{{music.title}}", 10, 0, "normal", w=62, scroll=True, vis=active),
              T("{{music.artist}}", 10, 9, c=GRAY, w=62, scroll=True, vis=active), B("{{music.percent}}", 0, 15, 72, 1, GREEN, vis=active, over=True),
              I("note", 4, 4, c=DIM, vis=silent), T("Тишина", 14, 4, "normal", DIM, vis=silent)],
        refresh=0.5))

    out.append(widget(
        "music.title", "Трек крупно", CAT, "Исполнитель и название большими буквами бегущей строкой.", "textformat.size",
        third=[T("{{music.title}}", 0, 4, "normal", "{{param.color}}", w=24, scroll=True, vis=active), I("note", 9, 4, c=DIM, vis=silent)],
        half=[T("{{music.line}}", 0, 4, "normal", "{{param.color}}", w=36, scroll=True, vis=active), I("note", 15, 4, c=DIM, vis=silent)],
        full=[T("{{music.line}}", 0, 3, "huge", "{{param.color}}", w=72, scroll=True, vis=active), I("note", 33, 4, c=DIM, vis=silent)],
        params=[color_param(GREEN)], refresh=0.5))

    out.append(widget(
        "music.progress", "Прогресс трека", CAT, "Сколько прошло и сколько длится трек, со шкалой.", "timeline.selection",
        third=[T("{{music.position}}", 12, 2, "tiny", a="center"), B("{{music.percent}}", 1, 10, 22, 4, GREEN)],
        half=[I("{{music.icon}}", 1, 1, c=GREEN), T("{{music.left}}", 35, 1, a="right"), B("{{music.percent}}", 1, 10, 34, 4, GREEN)],
        full=[I("{{music.icon}}", 1, 1, c=GREEN), T("{{music.position}}", 10, 1), T("{{music.duration}}", 71, 1, c=GRAY, a="right"),
              B("{{music.percent}}", 1, 10, 70, 4, GREEN)],
        refresh=0.5))

    out.append(widget(
        "music.eq", "Пляшущие столбики", CAT, "Столбики танцуют, пока играет музыка, и замирают на паузе. Не слушает звук — только украшение.", "chart.bar",
        third=[SP("anim.bars", 0, 0, 24, 16, "{{param.color}}", "{{param.color2}}", 2, vis=playing), I("pause", 9, 4, c=DIM, vis=paused)],
        half=[SP("anim.bars", 0, 0, 36, 16, "{{param.color}}", "{{param.color2}}", 2, vis=playing), I("pause", 15, 4, c=DIM, vis=paused)],
        full=[SP("anim.bars", 0, 0, 72, 16, "{{param.color}}", "{{param.color2}}", 2, vis=playing), I("pause", 33, 4, c=DIM, vis=paused)],
        params=[color_param(GREEN, "color", "Цвет слева"), color_param(CYAN, "color2", "Цвет справа")], refresh=0.1))

    out.append(widget(
        "music.player", "Плеер", CAT, "Какой плеер работает, играет он или стоит, и сколько осталось до конца трека.", "play.circle",
        third=[I("{{music.icon}}", 8, 0, c=GREEN), T("{{music.state|upper}}", 12, 10, "tiny", GRAY, "center")],
        half=[I("note", 15, 0, c=PINK), T("{{music.state|cap}}", 0, 9, w=36, a="center")],
        full=[I("note", 2, 4, c=PINK), T("{{music.app}}", 12, 1, c=GRAY), T("{{music.state|cap}}", 12, 9), T("{{music.left}}", 71, 5, a="right", vis=active)],
        refresh=1))

    return out
