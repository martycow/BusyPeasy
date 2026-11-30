from lib import *  # noqa: F401,F403

CAT = "Свет"
LC = "{{lights.color}}"


def widgets():
    out = []
    on, off = "{{lights.anyOn}} == 1", "{{lights.anyOn}} == 0"

    def bulb(x, y):
        return [I("bulb", x, y, vis=on), I("bulb-off", x, y, vis=off)]

    out.append(widget(
        "lights.status", "Лампы", CAT, "Сколько ламп сейчас горит из всех.", "lightbulb",
        third=bulb(8, 0) + [T("{{lights.on}}/{{lights.total}}", 12, 9, a="center")],
        half=bulb(1, 4) + [T("{{lights.on}}/{{lights.total}}", 35, 5, a="right")],
        full=bulb(2, 4) + [T("{{lights.on}}/{{lights.total}}", 12, 3, "large"), T("горят", 71, 6, c=GRAY, a="right", vis=on),
                           T("темно", 71, 6, c=GRAY, a="right", vis=off)],
        refresh=2))

    out.append(widget(
        "lights.color", "Цвет света", CAT, "Каким цветом сейчас светят лампы и насколько ярко.", "paintpalette",
        third=[R(2, 1, 20, 8, LC, radius=2), B("{{lights.brightness}}", 2, 11, 20, 3, LC)],
        half=[R(1, 2, 12, 12, LC, radius=3), T("{{lights.brightness}}%", 35, 5, a="right")],
        full=[R(1, 2, 24, 12, LC, radius=3), T("{{lights.brightness}}%", 71, 3, "large", a="right")],
        refresh=2))

    out.append(widget(
        "lights.brightness", "Яркость света", CAT, "Средняя яркость включённых ламп.", "sun.max",
        third=bulb(8, 0) + [B("{{lights.brightness}}", 2, 10, 20, 4, LC)],
        half=bulb(1, 0) + [T("{{lights.brightness}}%", 35, 1, a="right"), B("{{lights.brightness}}", 1, 10, 34, 4, LC)],
        full=bulb(1, 0) + [T("Яркость", 10, 1, c=GRAY), T("{{lights.brightness}}%", 71, 1, a="right"), B("{{lights.brightness}}", 1, 10, 70, 4, LC)],
        refresh=2))

    def glow(w):
        return [R(0, 0, w, 16, LC, "gradient_v", color2="#000000", vis=on), I("bulb-off", w // 2 - 4, 4, vis=off)]

    out.append(widget(
        "lights.glow", "Отблеск ламп", CAT, "Экран светится цветом ваших ламп — просто украшение.", "light.max",
        third=glow(24), half=glow(36), full=glow(72), refresh=2))

    return out
