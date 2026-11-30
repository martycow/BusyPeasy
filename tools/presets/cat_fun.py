from lib import *  # noqa: F401,F403

CAT = "Забавное"
EVERY = P("every", "Новый бросок каждые, секунд", "10", "number")
SPEED = P("speed", "Скорость (1 — обычная)", "1", "number")


def widgets():
    out = []

    def wait(w):
        return B("{{fun.progress}}", 0, 15, w, 1, DIM)

    out.append(widget(
        "fun.dice", "Кубики", CAT, "Два игральных кубика, которые сами бросаются раз в несколько секунд.", "dice",
        third=[I("{{fun.diceIcon}}", 2, 4), I("{{fun.dice2Icon}}", 14, 4)],
        half=[I("{{fun.diceIcon}}", 2, 4), I("{{fun.dice2Icon}}", 12, 4), T("{{fun.diceSum}}", 35, 4, "normal", YELLOW, "right")],
        full=[I("{{fun.diceIcon}}", 10, 4), I("{{fun.dice2Icon}}", 22, 4), T("= {{fun.diceSum}}", 36, 4, "normal", YELLOW), wait(72)],
        params=[EVERY], refresh=0.5))

    out.append(widget(
        "fun.coin", "Монетка", CAT, "Орёл или решка — когда не можете решить.", "centsign.circle",
        third=[I("{{fun.coinIcon}}", 8, 0), T("{{fun.coin|upper}}", 12, 10, "tiny", YELLOW, "center")],
        half=[I("{{fun.coinIcon}}", 1, 4), T("{{fun.coin}}", 35, 5, c=YELLOW, a="right")],
        full=[I("{{fun.coinIcon}}", 12, 4), T("{{fun.coin}}", 24, 4, "normal", YELLOW), wait(72)],
        params=[EVERY], refresh=0.5))

    bc = "{{fun.ballColor}}"
    out.append(widget(
        "fun.ball", "Шар предсказаний", CAT, "Задайте вопрос про себя и посмотрите на ответ шара.", "8.circle",
        third=[I("ball8", 8, 0), T("{{fun.ball}}", 0, 9, c=bc, w=24, scroll=True)],
        half=[T("{{fun.ball}}", 0, 4, "normal", bc, w=36, scroll=True)],
        full=[I("ball8", 1, 4), T("{{fun.ball}}", 10, 4, "normal", bc, "center", w=62, scroll=True)],
        params=[P("every", "Новый ответ каждые, секунд", "20", "number")], refresh=0.1))

    yc = "{{fun.yesnoColor}}"
    out.append(widget(
        "fun.yesno", "Да или нет", CAT, "Случайный ответ: да или нет.", "questionmark.circle",
        third=[T("{{fun.yesno}}", 12, 4, "normal", yc, "center")],
        half=[T("{{fun.yesno}}", 18, 3, "large", yc, "center")],
        full=[T("{{fun.yesno}}", 36, 3, "huge", yc, "center"), wait(72)],
        params=[EVERY], refresh=0.5))

    out.append(widget(
        "fun.number", "Случайное число", CAT, "Число от 1 до того, что вы зададите.", "number.circle",
        third=[T("{{fun.number}}", 12, 4, "normal", "{{fun.color}}", "center")],
        half=[T("{{fun.number}}", 18, 3, "large", "{{fun.color}}", "center")],
        full=[T("{{fun.number}}", 36, 3, "huge", "{{fun.color}}", "center"), wait(72)],
        params=[P("max", "Самое большое число", "100", "number"), EVERY], refresh=0.5))

    def card(x):
        return [R(x, 0, 22, 16, GRAY, "stroke"), T("{{fun.card}}", x + 11, 4, "normal", "{{fun.cardColor}}", "center", over=True)]

    out.append(widget(
        "fun.card", "Случайная карта", CAT, "Карта из колоды: вытягивается сама раз в несколько секунд.", "suit.heart",
        third=card(1), half=card(7), full=card(25) + [wait(72)],
        params=[EVERY], refresh=0.5))

    out.append(widget(
        "fun.rps", "Камень, ножницы, бумага", CAT, "Что выбросит BUSY Bar? Сыграйте с ним.", "hand.raised",
        third=[I("{{fun.rpsIcon}}", 8, 4)],
        half=[I("{{fun.rpsIcon}}", 14, 0), T("{{fun.rps|upper}}", 18, 10, "tiny", a="center")],
        full=[I("{{fun.rpsIcon}}", 8, 4), T("{{fun.rps}}", 20, 4, "normal"), wait(72)],
        params=[EVERY], refresh=0.5))

    out.append(widget(
        "fun.lotto", "Лотерея", CAT, "Шесть счастливых чисел из 45.", "ticket",
        third=[T("{{fun.lotto}}", 0, 5, c=YELLOW, w=24, scroll=True)],
        half=[T("{{fun.lotto}}", 0, 5, c=YELLOW, w=36, scroll=True)],
        full=[T("{{fun.lotto}}", 36, 5, "tiny", YELLOW, "center"), R(0, 0, 72, 1, DIM), R(0, 15, 72, 1, DIM)],
        params=[P("every", "Новые числа каждые, секунд", "60", "number")], refresh=0.1))

    def rainbow(w):
        return [R(0, 0, w, 16, "{{anim.rainbow}}", "gradient", color2="{{anim.rainbow3}}")]

    out.append(widget(
        "anim.rainbow", "Радуга", CAT, "Плавный перелив цветов.", "rainbow",
        third=rainbow(24), half=rainbow(36), full=rainbow(72), params=[SPEED], refresh=0.1))

    def waves(w):
        return [S("anim.wave2", 0, 0, w, 16, BLUE), S("anim.wave", 0, 3, w, 13, CYAN, "line", over=True)]

    out.append(widget(
        "anim.wave", "Волны", CAT, "Две волны бегут навстречу друг другу.", "water.waves",
        third=waves(24), half=waves(36), full=waves(72), params=[SPEED], refresh=0.1))

    out.append(widget(
        "anim.pulse", "Пульс", CAT, "Сердце бьётся, по экрану бежит линия кардиограммы.", "waveform.path.ecg",
        third=[S("anim.pulseLine", 0, 1, 24, 14, RED, "line")],
        half=[I("heart-{{anim.frame2}}", 1, 4), S("anim.pulseLine", 10, 1, 26, 14, RED, "line")],
        full=[I("heart-{{anim.frame2}}", 1, 4), S("anim.pulseLine", 10, 1, 62, 14, RED, "line")],
        params=[SPEED], refresh=0.1))

    def fire(w):
        return [S("anim.fire", 0, 2, w, 14, RED, "bars", min=0, max=1), S("anim.fire", 0, 8, w, 8, YELLOW, "bars", min=0.3, max=1.2, over=True)]

    out.append(widget(
        "anim.fire", "Огонь", CAT, "Пляшущее пламя — для уюта.", "flame",
        third=fire(24), half=fire(36), full=fire(72), params=[SPEED], refresh=0.1))

    def rain(w):
        # a column from the drop down to the floor, then a black one that starts a little lower: what is left is a short falling streak
        return [S("anim.rain", 0, 0, w, 16, "{{param.color}}", "bars", min=0, max=1), S("anim.rain", 0, 3, w, 13, "#000000", "bars", min=0, max=1, over=True)]

    out.append(widget(
        "anim.rain", "Цифровой дождь", CAT, "Зелёные капли падают, как в «Матрице».", "cloud.rain",
        third=rain(24), half=rain(36), full=rain(72), params=[color_param(GREEN), SPEED], refresh=0.1))

    def bars(w):
        return [SP("anim.bars", 0, 0, w, 16, "{{param.color}}", "{{param.color2}}", 2)]

    out.append(widget(
        "anim.eq", "Эквалайзер-украшение", CAT, "Столбики, которые пляшут сами по себе, без звука.", "chart.bar.xaxis",
        third=bars(24), half=bars(36), full=bars(72),
        params=[color_param(PURPLE, "color", "Цвет слева"), color_param(ORANGE, "color2", "Цвет справа"), SPEED], refresh=0.1))

    cow = "cow-{{anim.blink}}"
    out.append(widget(
        "fun.cow", "Корова-подружка", CAT, "Корова моргает и говорит добрые слова.", "pawprint",
        third=[I(cow, 8, 4)],
        half=[I(cow, 2, 4), T("МУ!", 35, 4, "normal", PINK, "right")],
        full=[I(cow, 2, 4), T("{{quote.cheer}}", 12, 4, "normal", PINK, w=60, scroll=True)],
        params=[P("every", "Новая фраза каждые, секунд", "120", "number")], refresh=0.1))

    pac = "pac-{{anim.frame2}}"
    out.append(widget(
        "fun.pacman", "Пакман", CAT, "Жёлтый обжора щёлкает ртом и гонится за точками.", "gamecontroller",
        third=[I(pac, 3, 4), R(13, 7, 2, 2, WHITE), R(19, 7, 2, 2, WHITE)],
        half=[I(pac, 2, 4), R(12, 7, 2, 2, WHITE), R(18, 7, 2, 2, WHITE), I("ghost-red", 26, 4)],
        full=[I(pac, 4, 4)] + [R(x, 7, 2, 2, WHITE) for x in range(15, 52, 7)] + [I("ghost-red", 54, 4), I("ghost", 63, 4)],
        params=[SPEED], refresh=0.1))

    inv = "invader-{{anim.frame2}}"
    out.append(widget(
        "fun.invaders", "Космические захватчики", CAT, "Пришельцы из старой игры перебирают лапками.", "sparkles",
        third=[I(inv, 8, 4)],
        half=[I(inv, 5, 4), I(inv, 23, 4)],
        full=[I(inv, x, 4) for x in (4, 18, 32, 46, 60)],
        params=[SPEED], refresh=0.1))

    out.append(widget(
        "clock.binary", "Двоичные часы", CAT, "Время нулями и единицами: сверху часы, снизу минуты.", "01.square",
        third=[T("{{time.binH}}", 12, 2, "tiny", GREEN, "center"), T("{{time.binM}}", 12, 9, "tiny", GREEN, "center")],
        half=[T("{{time.binH}}", 18, 1, c=GREEN, a="center"), T("{{time.binM}}", 18, 9, c=GREEN, a="center")],
        full=[T("{{time.binH}}:{{time.binM}}", 36, 4, "normal", GREEN, "center")],
        refresh=1))

    hm = "{{time.HH}}{{time.colon}}{{time.mm}}"
    out.append(widget(
        "clock.rainbow", "Радужные часы", CAT, "Часы, которые плавно меняют цвет.", "clock.badge",
        third=[T("{{time.HH}}:{{time.mm}}", 12, 5, "tiny", "{{anim.rainbow}}", "center")],
        half=[T(hm, 18, 3, "large", "{{anim.rainbow}}", "center")],
        full=[T(hm, 36, 3, "huge", "{{anim.rainbow}}", "center")],
        params=[SPEED], refresh=0.1))

    out.append(widget(
        "count.since", "Дней без происшествий", CAT, "Счётчик дней с выбранной даты: без багов, без сладкого, без опозданий.", "calendar.badge.checkmark",
        third=[T("{{count.since}}", 12, 0, "normal", GREEN, "center"), T("дней", 12, 9, c=GRAY, a="center")],
        half=[T("{{count.since}}", 18, 0, "normal", GREEN, "center"), T("дней", 18, 9, c=GRAY, a="center")],
        full=[T("{{count.since}}", 1, 3, "bold", GREEN), T("дней", 27, 1, c=GRAY), T("{{param.label}}", 27, 9, w=45, scroll=True)],
        params=[P("date", "С какой даты считать (2026-01-01)", "2026-01-01"), P("label", "Подпись", "без багов")], refresh=60))

    out.append(widget(
        "sky.zodiac", "Знак зодиака", CAT, "Какой сейчас знак зодиака и время года.", "star.circle",
        third=[I("star", 8, 0), T("{{sky.zodiac}}", 0, 9, c=PURPLE, w=24, scroll=True)],
        half=[T("{{sky.zodiac|upper}}", 18, 2, "tiny", PURPLE, "center"), T("{{sky.season|upper}}", 18, 9, "tiny", GRAY, "center")],
        full=[I("star", 2, 4), T("{{sky.zodiac}}", 12, 0, "normal", PURPLE), T("{{sky.season}}", 12, 9, c=GRAY)],
        refresh=600))

    return out
