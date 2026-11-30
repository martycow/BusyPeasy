from lib import *  # noqa: F401,F403

CAT = "Финансы"


def coin(id, name, summary, default):
    c = "{{crypto.color}}"
    return widget(
        id, name, CAT, summary, "bitcoinsign.circle",
        third=[T("{{crypto.short}}", 12, 2, "tiny", a="center"), T("{{crypto.changeText}}", 12, 9, "tiny", c, "center")],
        half=[T("{{crypto.short}}", 18, 0, "normal", a="center"), T("{{crypto.changeText}}", 18, 9, c=c, a="center")],
        full=[I("{{crypto.coinIcon}}", 1, 4), T("{{crypto.symbol}}", 10, 1, c=GRAY), T("{{crypto.changeText}}", 10, 9, c=c),
              T("{{crypto.short}}", 71, 3, "bold", a="right")],
        params=[P("coin", "Монета (bitcoin, ethereum, BTC…)", default), P("currency", "Валюта цены", "usd")],
        alerts=[alert("{{crypto.change}} >= 5", "coin", GREEN, 3600), alert("{{crypto.change}} <= -5", "fail", RED, 3600)], refresh=30)


def pair(id, name, summary, a, b):
    c = "{{fx.color}}"
    return widget(
        id, name, CAT, summary, "dollarsign.arrow.circlepath",
        third=[T("{{fx.from}}", 12, 1, c=GRAY, a="center"), T("{{fx.short}}", 12, 9, "tiny", a="center")],
        half=[T("{{fx.short}}", 18, 0, "normal", a="center"), T("{{fx.from}}/{{fx.to}}", 18, 10, "tiny", GRAY, "center")],
        full=[T("{{fx.pair}}", 1, 1, c=GRAY), T("{{fx.changeText}}", 1, 9, c=c), T("{{fx.short}}", 71, 3, "bold", a="right")],
        params=[P("from", "Какую валюту считаем", a), P("to", "В какой валюте цена", b)], refresh=60)


def widgets():
    out = []
    out.append(coin("crypto.price", "Криптовалюта", "Цена монеты и изменение за сутки. Сообщит о скачке на 5 %.", "bitcoin"))
    out.append(coin("crypto.eth", "Ethereum", "Цена Ethereum и изменение за сутки.", "ethereum"))

    c = "{{crypto.color}}"
    out.append(widget(
        "crypto.chart", "Криптовалюта: график", CAT, "Цена монеты и график за последние три дня.", "chart.line.uptrend.xyaxis",
        third=[T("{{crypto.short}}", 12, 0, "tiny", a="center"), S("crypto.price.history", 0, 7, 24, 9, c)],
        half=[T("{{crypto.short}}", 18, 0, a="center"), S("crypto.price.history", 0, 8, 36, 8, c)],
        full=[T("{{crypto.symbol}}", 1, 1, c=GRAY), T("{{crypto.short}}", 1, 9), S("crypto.price.history", 28, 1, 44, 14, c)],
        params=[P("coin", "Монета (bitcoin, ethereum, BTC…)", "bitcoin"), P("currency", "Валюта цены", "usd")], refresh=30))

    out.append(widget(
        "crypto.range", "Криптовалюта: размах дня", CAT, "Где сейчас цена между минимумом и максимумом за сутки.", "arrow.left.and.right",
        third=[T("{{crypto.short}}", 12, 2, "tiny", a="center"), B("{{crypto.range}}", 1, 10, 22, 4, c)],
        half=[T("{{crypto.symbol}}", 0, 1, "tiny", GRAY), T("{{crypto.short}}", 36, 1, "tiny", a="right"), B("{{crypto.range}}", 1, 10, 34, 4, c)],
        full=[T("{{crypto.symbol}}", 1, 1, c=GRAY), T("{{crypto.short}}", 71, 1, a="right"), T("{{crypto.low}}", 0, 10, "tiny", GRAY),
              B("{{crypto.range}}", 26, 10, 20, 4, c), T("{{crypto.high}}", 72, 10, "tiny", GRAY, "right")],
        params=[P("coin", "Монета (bitcoin, ethereum, BTC…)", "bitcoin"), P("currency", "Валюта цены", "usd")], refresh=30))

    out.append(pair("fx.rate", "Курс доллара", "Сколько стоит доллар и как курс изменился за день. Валюты можно поменять.", "USD", "RUB"))
    out.append(pair("fx.eur", "Курс евро", "Сколько стоит евро и как курс изменился за день.", "EUR", "RUB"))

    sc = "{{stock.color}}"
    out.append(widget(
        "stock.quote", "Акция", CAT, "Цена акции и изменение за день. Данные могут отставать на 15 минут.", "chart.bar.xaxis",
        third=[T("{{stock.symbol|trunc:4}}", 12, 1, c=GRAY, a="center"), T("{{stock.short}}", 12, 9, "tiny", a="center")],
        half=[T("{{stock.short}}", 18, 0, "normal", a="center"), T("{{stock.changeText}}", 18, 9, c=sc, a="center")],
        full=[T("{{stock.symbol}}", 1, 1, c=GRAY), T("{{stock.changeText}}", 1, 9, c=sc), T("{{stock.short}}", 71, 3, "bold", a="right")],
        params=[P("symbol", "Тикер (AAPL, MSFT, SBER.ME…)", "AAPL")], refresh=60))

    out.append(widget(
        "stock.chart", "Акция: график", CAT, "Цена акции и её график за торговый день.", "chart.xyaxis.line",
        third=[T("{{stock.short}}", 12, 0, "tiny", a="center"), S("stock.price.history", 0, 7, 24, 9, sc)],
        half=[T("{{stock.short}}", 18, 0, a="center"), S("stock.price.history", 0, 8, 36, 8, sc)],
        full=[T("{{stock.symbol}}", 1, 1, c=GRAY, w=35), T("{{stock.short}}", 1, 9), S("stock.price.history", 37, 1, 35, 14, sc)],
        params=[P("symbol", "Тикер (AAPL, MSFT, SBER.ME…)", "AAPL")], refresh=60))

    return out
