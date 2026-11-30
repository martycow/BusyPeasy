from lib import *  # noqa: F401,F403

CAT = "Звук"


def widgets():
    out = []
    colors = [color_param(GREEN, "color", "Цвет слева"), color_param(PINK, "color2", "Цвет справа")]

    out.append(widget(
        "audio.spectrum", "Спектр звука", CAT, "Столбики частот того, что сейчас звучит на Mac.", "waveform",
        third=[SP("audio.bands", 0, 0, 24, 16, "{{param.color}}", "{{param.color2}}", 2)],
        half=[SP("audio.bands", 0, 0, 36, 16, "{{param.color}}", "{{param.color2}}", 2)],
        full=[SP("audio.bands", 0, 0, 72, 16, "{{param.color}}", "{{param.color2}}", 2)],
        params=colors, refresh=0.1))

    lv = "{{audio.level}}"
    out.append(widget(
        "audio.level", "Уровень звука", CAT, "Насколько громко сейчас звучит Mac, шкалой из сегментов.", "speaker.wave.2",
        third=[T(lv, 12, 1, "tiny", a="center"), B(lv, 2, 8, 19, 6, "{{audio.level|ramp}}", style="segments", radius=5)],
        half=[T("VU", 1, 1, "tiny", GRAY), T(lv, 36, 1, "tiny", a="right"), B(lv, 1, 8, 34, 6, "{{audio.level|ramp}}", style="segments", radius=7)],
        full=[T("VU", 1, 1, "tiny", GRAY), T(lv, 72, 1, "tiny", a="right"), B(lv, 1, 8, 69, 6, "{{audio.level|ramp}}", style="segments", radius=14)],
        refresh=0.1))

    beat = "{{audio.beat}} == 1"
    out.append(widget(
        "audio.bpm", "Темп музыки", CAT, "Сколько ударов в минуту в музыке, которая сейчас играет. Точка мигает в такт.", "metronome",
        third=[T("{{audio.bpm}}", 12, 0, "normal", a="center"), T("BPM", 12, 10, "tiny", GRAY, "center")],
        half=[T("{{audio.bpm}}", 14, 0, "normal", a="center"), T("BPM", 14, 10, "tiny", GRAY, "center"), R(29, 5, 5, 5, PINK, radius=2, vis=beat)],
        full=[I("note", 2, 4, c=PINK), T("{{audio.bpm}}", 12, 3, "large"), T("BPM", 36, 6, c=GRAY), R(60, 4, 8, 8, PINK, radius=4, vis=beat)],
        refresh=0.1))

    out.append(widget(
        "audio.wave", "Волна громкости", CAT, "График громкости за последние секунды.", "waveform.path",
        third=[S("audio.level.history", 0, 0, 24, 16, "{{param.color}}", min=0, max=100)],
        half=[S("audio.level.history", 0, 0, 36, 16, "{{param.color}}", min=0, max=100)],
        full=[S("audio.level.history", 0, 0, 72, 16, "{{param.color}}", min=0, max=100)],
        params=[color_param(CYAN)], refresh=0.1))

    def column(key, x, w, c):
        return B("{{audio.%s}}" % key, x, 0, w, 10, c, style="v")

    out.append(widget(
        "audio.tone", "Низкие, средние, высокие", CAT, "Три столбика: сколько в звуке басов, середины и верхов.", "slider.vertical.3",
        third=[B("{{audio.bass}}", 1, 0, 6, 16, RED, style="v"), B("{{audio.mid}}", 9, 0, 6, 16, YELLOW, style="v"), B("{{audio.treble}}", 17, 0, 6, 16, CYAN, style="v")],
        half=[column("bass", 1, 10, RED), column("mid", 13, 10, YELLOW), column("treble", 25, 10, CYAN),
              T("НЧ", 6, 11, "tiny", GRAY, "center"), T("СЧ", 18, 11, "tiny", GRAY, "center"), T("ВЧ", 30, 11, "tiny", GRAY, "center")],
        full=[column("bass", 3, 20, RED), column("mid", 26, 20, YELLOW), column("treble", 49, 20, CYAN),
              T("НИЗ", 13, 11, "tiny", GRAY, "center"), T("СЕР", 36, 11, "tiny", GRAY, "center"), T("ВЕРХ", 59, 11, "tiny", GRAY, "center")],
        refresh=0.1))

    out.append(widget(
        "mac.volume", "Громкость Mac", CAT, "Громкость звука на Mac. Значок перечёркнут, когда звук выключен.", "speaker.wave.3",
        third=[I("{{mac.volumeIcon}}", 8, 0), B("{{mac.volume}}", 2, 10, 20, 4, CYAN)],
        half=[I("{{mac.volumeIcon}}", 1, 0), T("{{mac.volume}}%", 35, 1, a="right"), B("{{mac.volume}}", 1, 10, 34, 4, CYAN)],
        full=[I("{{mac.volumeIcon}}", 1, 4), T("{{mac.volume}}%", 11, 3, "large"), B("{{mac.volume}}", 42, 6, 29, 4, CYAN)],
        refresh=0.5))

    out.append(widget(
        "mac.output", "Куда идёт звук", CAT, "Название устройства, через которое Mac сейчас играет звук.", "hifispeaker",
        third=[I("headphones", 8, 0, c=CYAN), T("{{mac.output}}", 0, 9, w=24, a="center", scroll=True)],
        half=[T("{{mac.output}}", 0, 4, "normal", w=36, a="center", scroll=True)],
        full=[I("headphones", 2, 4, c=CYAN), T("{{mac.output}}", 12, 4, "normal", w=60, scroll=True)],
        refresh=2))

    return out
