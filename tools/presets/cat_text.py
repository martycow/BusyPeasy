from lib import *  # noqa: F401,F403

CAT = "Текст и статусы"
BLACK = "#000000"
PC = "{{param.color}}"


def plate(w, color):
    return R(0, 0, w, 16, color, radius=3)


def widgets():
    out = []

    out.append(widget(
        "text.static", "Свой текст", CAT, "Любая надпись. Длинная надпись побежит строкой.", "textformat",
        third=[T("{{param.text}}", 0, 5, c=PC, a="center", w=24, scroll=True)],
        half=[T("{{param.text}}", 0, 5, c=PC, a="center", w=36, scroll=True)],
        full=[T("{{param.text}}", 0, 4, "normal", PC, "center", w=72, scroll=True)],
        params=[P("text", "Текст", "Привет!"), color_param()], refresh=0.1))

    out.append(widget(
        "text.big", "Крупный текст", CAT, "Надпись самым большим шрифтом.", "textformat.size.larger",
        third=[T("{{param.text}}", 0, 4, "normal", PC, "center", w=24, scroll=True)],
        half=[T("{{param.text}}", 0, 3, "huge", PC, "center", w=36, scroll=True)],
        full=[T("{{param.text}}", 0, 3, "huge", PC, "center", w=72, scroll=True)],
        params=[P("text", "Текст", "BUSY"), color_param(YELLOW)], refresh=0.1))

    def ticker(w, font, y):
        return [R(0, 0, w, 1, "{{param.accent}}"), T("{{param.text}}", 0, y, font, PC, w=w, scroll=True), R(0, 15, w, 1, "{{param.accent}}")]

    out.append(widget(
        "text.scroll", "Бегущая строка", CAT, "Длинный текст бежит справа налево между двумя цветными линиями.", "arrow.left.to.line",
        third=ticker(24, "small", 5), half=ticker(36, "normal", 4), full=ticker(72, "normal", 4),
        params=[P("text", "Текст", "Добро пожаловать! Заходите, не стесняйтесь."), color_param(), color_param(ORANGE, "accent", "Цвет линий")], refresh=0.1))

    out.append(widget(
        "text.two", "Две строки", CAT, "Две короткие надписи друг под другом, у каждой свой цвет.", "text.alignleft",
        third=[T("{{param.line1}}", 0, 1, c=PC, a="center", w=24, scroll=True), T("{{param.line2}}", 0, 9, c="{{param.color2}}", a="center", w=24, scroll=True)],
        half=[T("{{param.line1}}", 0, 1, c=PC, a="center", w=36, scroll=True), T("{{param.line2}}", 0, 9, c="{{param.color2}}", a="center", w=36, scroll=True)],
        full=[T("{{param.line1}}", 0, 1, c=PC, a="center", w=72, scroll=True), T("{{param.line2}}", 0, 9, c="{{param.color2}}", a="center", w=72, scroll=True)],
        params=[P("line1", "Первая строка", "Марти"), P("line2", "Вторая строка", "дома"), color_param(), color_param(GRAY, "color2", "Цвет второй строки")],
        refresh=0.1))

    out.append(widget(
        "status.onair", "В эфире", CAT, "Красная табличка ON AIR с мигающей точкой — для звонков и записи.", "dot.radiowaves.left.and.right",
        third=[plate(24, RED), T("ON", 12, 1, c=WHITE, a="center"), T("AIR", 12, 9, c=WHITE, a="center")],
        half=[plate(36, RED), T("ON AIR", 18, 5, c=WHITE, a="center")],
        full=[plate(72, RED), R(6, 6, 4, 4, WHITE, radius=2, blink=True), T("ON AIR", 38, 4, "normal", WHITE, "center")],
        refresh=0.5))

    out.append(widget(
        "status.dnd", "Не беспокоить", CAT, "Просьба не отвлекать.", "moon.fill",
        third=[I("noentry", 8, 0), T("ТИХО", 12, 9, c=RED, a="center")],
        half=[T("НЕ", 18, 1, c=RED, a="center"), T("МЕШАТЬ", 18, 9, c=RED, a="center")],
        full=[R(0, 0, 72, 2, RED), T("НЕ БЕСПОКОИТЬ", 36, 5, c=WHITE, a="center"), R(0, 14, 72, 2, RED)],
        refresh=5))

    out.append(widget(
        "status.brb", "Скоро вернусь", CAT, "Табличка «отошёл» с вашей припиской, например во сколько вернётесь.", "figure.walk.departure",
        third=[I("coffee", 8, 0), T("BRB", 12, 9, c=YELLOW, a="center")],
        half=[I("coffee", 14, 0), T("ВЕРНУСЬ", 18, 9, c=YELLOW, a="center")],
        full=[T("Скоро вернусь", 36, 1, c=YELLOW, a="center"), T("{{param.note}}", 0, 9, c=GRAY, a="center", w=72, scroll=True)],
        params=[P("note", "Приписка", "буду в 15:00")], refresh=0.1))

    out.append(widget(
        "status.name", "Табличка с именем", CAT, "Имя и подпись под ним: должность, команда, что угодно.", "person.text.rectangle",
        third=[T("{{param.name}}", 0, 5, c=PC, a="center", w=24, scroll=True)],
        half=[T("{{param.name}}", 0, 0, "normal", PC, "center", w=36, scroll=True), T("{{param.role}}", 0, 9, c=GRAY, a="center", w=36, scroll=True)],
        full=[T("{{param.name}}", 0, 0, "normal", PC, "center", w=72, scroll=True), T("{{param.role}}", 0, 9, c=GRAY, a="center", w=72, scroll=True)],
        params=[P("name", "Имя", "Марти"), P("role", "Подпись", "разработчик"), color_param(CYAN)], refresh=0.1))

    out.append(widget(
        "status.free", "Свободен, заходите", CAT, "Зелёная табличка: можно подойти и отвлечь.", "door.left.hand.open",
        third=[plate(24, GREEN), T("OK", 12, 3, "large", BLACK, "center")],
        half=[plate(36, GREEN), T("ЗАХОДИ", 18, 5, c=BLACK, a="center")],
        full=[plate(72, GREEN), T("ЗАХОДИТЕ", 36, 4, "normal", BLACK, "center")],
        refresh=5))

    out.append(widget(
        "status.meeting", "На встрече", CAT, "Табличка «на встрече» — поставьте её вручную перед звонком.", "person.2",
        third=[I("chat", 8, 0, c=ORANGE), T("ЗАНЯТ", 12, 10, "tiny", ORANGE, "center")],
        half=[T("НА", 18, 1, c=ORANGE, a="center"), T("ВСТРЕЧЕ", 18, 9, c=ORANGE, a="center")],
        full=[I("chat", 2, 5, c=ORANGE), T("НА ВСТРЕЧЕ", 12, 4, "normal", ORANGE)],
        refresh=5))

    out.append(widget(
        "status.lunch", "Обед", CAT, "Табличка «обед» и время, до которого вас не будет.", "fork.knife",
        third=[I("coffee", 8, 0), T("ОБЕД", 12, 9, c=YELLOW, a="center")],
        half=[I("coffee", 1, 4), T("ОБЕД", 35, 5, c=YELLOW, a="right")],
        full=[I("coffee", 3, 4), T("ОБЕД", 15, 3, "large", YELLOW), T("{{param.until|trunc:5}}", 71, 5, c=GRAY, a="right")],
        params=[P("until", "До скольки (чч:мм)", "14:00")], refresh=5))

    out.append(widget(
        "status.focus", "В фокусе", CAT, "Табличка «работаю сосредоточенно».", "scope",
        third=[I("focus", 8, 4, c=PURPLE)],
        half=[I("focus", 14, 0, c=PURPLE), T("ФОКУС", 18, 9, c=PURPLE, a="center")],
        full=[I("focus", 3, 4, c=PURPLE), T("В ФОКУСЕ", 14, 4, "normal", PURPLE)],
        refresh=5))

    air = "{{mac.onAir}} == 1"
    meet = "{{mac.onAir}} == 0 && {{cal.now}} == 1"
    away = "{{mac.onAir}} == 0 && {{cal.now}} == 0 && {{mac.away}} == 1"
    here = "{{mac.onAir}} == 0 && {{cal.now}} == 0 && {{mac.away}} == 0"
    states = [(air, RED, "В ЭФИРЕ", "В ЭФИРЕ"), (meet, ORANGE, "ВСТРЕЧА", "ВСТРЕЧА"), (away, GRAY, "ОТОШЁЛ", "ОТОШЁЛ"), (here, GREEN, "НА МЕСТЕ", "Я ТУТ")]
    out.append(widget(
        "status.auto", "Автостатус", CAT, "Сам выбирает надпись: в эфире (занят микрофон или камера), встреча по календарю, отошёл или на месте.", "wand.and.stars",
        third=[R(6, 2, 12, 12, c, radius=6, vis=cond) for cond, c, _, _ in states],
        half=[T(short, 18, 5, c=c, a="center", vis=cond) for cond, c, _, short in states],
        full=[T(text, 36, 4, "normal", c, "center", vis=cond) for cond, c, text, _ in states] + [R(0, 15, 72, 1, c, vis=cond) for cond, c, _, _ in states],
        refresh=1))

    parts = [("утро", "Доброе", "утро", "sunrise"), ("день", "Добрый", "день", "sun"), ("вечер", "Добрый", "вечер", "sunset"), ("ночь", "Доброй", "ночи", "moon")]
    third, half, full = [], [], []
    for part, word1, word2, icon in parts:
        cond = "{{time.partOfDay}} == " + part
        third.append(I(icon, 8, 4, vis=cond))
        half += [T(word1, 18, 0, "normal", PC, "center", vis=cond), T(word2, 18, 9, c="{{param.accent}}", a="center", vis=cond)]
        full.append(T(word1 + " " + word2, 36, 0, "normal", PC, "center", vis=cond))
    full.append(T("{{param.name}}", 0, 9, c="{{param.accent}}", a="center", w=72, scroll=True))
    out.append(widget(
        "text.greeting", "Приветствие", CAT, "«Доброе утро», «Добрый день» или «Добрый вечер» по времени суток — и ваше имя.", "hand.wave",
        third=third, half=half, full=full,
        params=[P("name", "Имя", "Марти"), color_param(), color_param(ORANGE, "accent", "Второй цвет")], refresh=30))

    quote = [P("every", "Менять каждые, секунд", "60", "number"), P("lang", "Язык", "", "choice", ["", "ru", "en"]), color_param()]
    out.append(widget(
        "quote.daily", "Цитата", CAT, "Короткие цитаты и пословицы, которые сменяют друг друга.", "quote.bubble",
        third=[T("{{quote.full}}", 0, 5, c=PC, w=24, scroll=True)],
        half=[T("{{quote.full}}", 0, 4, "normal", PC, w=36, scroll=True)],
        full=[T("{{quote.text}}", 0, 0, "normal", PC, w=72, scroll=True), T("{{quote.author}}", 0, 9, c=GRAY, a="right", w=72, scroll=True)],
        params=quote, refresh=0.1))

    out.append(widget(
        "quote.tip", "Напоминание о себе", CAT, "Добрые напоминания: выпить воды, размяться, отдохнуть глазами.", "drop",
        third=[I("drop", 9, 0), T("{{quote.tip}}", 0, 9, w=24, scroll=True)],
        half=[T("{{quote.tip}}", 0, 4, "normal", CYAN, w=36, scroll=True)],
        full=[I("drop", 1, 4), T("{{quote.tip}}", 10, 4, "normal", CYAN, w=62, scroll=True)],
        params=[P("every", "Менять каждые, секунд", "300", "number")], refresh=0.1))

    out.append(widget(
        "quote.cheer", "Доброе слово", CAT, "Короткая поддержка, которая меняется время от времени.", "heart",
        third=[I("heart", 8, 0), T("{{quote.cheer}}", 0, 9, c=PINK, w=24, scroll=True)],
        half=[T("{{quote.cheer}}", 0, 4, "normal", PINK, w=36, scroll=True)],
        full=[I("heart", 1, 4), T("{{quote.cheer}}", 10, 4, "normal", PINK, w=62, scroll=True)],
        params=[P("every", "Менять каждые, секунд", "300", "number")], refresh=0.1))

    return out
