from lib import *  # noqa: F401,F403

CAT = "Погода"
CITY = P("city", "Город (пусто — по вашему адресу в сети)", "")
UNITS = P("units", "Градусы", "C", "choice", ["C", "F"])
TEMP = "{{weather.temp}}°"
TCOLOR = "{{weather.color}}"


def widgets():
    out = []

    out.append(widget(
        "weather.now", "Погода сейчас", CAT, "Значок погоды, температура и одно слово о погоде.", "cloud.sun",
        third=[I("{{weather.icon}}", 8, 0), T(TEMP, 12, 9, c=TCOLOR, a="center")],
        half=[I("{{weather.icon}}", 1, 0), T(TEMP, 35, 0, "medium", TCOLOR, "right"), T("{{weather.text}}", 0, 9, c=GRAY, a="center", w=36, scroll=True)],
        full=[I("{{weather.icon}}", 0, 0), T("{{weather.text}}", 8, 1), T("{{weather.city|trunc:7}}", 8, 9, c=GRAY),
              T(TEMP, 71, 3, "bold", TCOLOR, "right")],
        params=[CITY, UNITS], refresh=30))

    out.append(widget(
        "weather.detail", "Погода подробно", CAT, "Температура, как ощущается, ветер и влажность.", "thermometer.medium",
        third=[T(TEMP, 12, 1, c=TCOLOR, a="center"), T("{{weather.feels}}°", 12, 9, c=GRAY, a="center")],
        half=[I("{{weather.icon}}", 0, 0), T(TEMP, 35, 1, c=TCOLOR, a="right"), T("{{weather.wind}}м/с", 35, 9, "normal", a="right")],
        full=[I("{{weather.icon}}", 0, 0), T(TEMP, 9, 1, c=TCOLOR), T("как {{weather.feels}}°", 71, 1, c=GRAY, a="right"),
              I("wind", 0, 9, c=GRAY), T("{{weather.wind}}м/с", 9, 9, "normal"), I("drop", 43, 9), T("{{weather.humidity}}%", 71, 9, c=CYAN, a="right")],
        params=[CITY, UNITS], refresh=30))

    out.append(widget(
        "weather.range", "Максимум и минимум", CAT, "Самая высокая и самая низкая температура сегодня.", "thermometer.sun",
        third=[T("↑{{weather.high}}°", 12, 1, c=ORANGE, a="center"), T("↓{{weather.low}}°", 12, 9, c=CYAN, a="center")],
        half=[I("thermo", 2, 4), T("↑{{weather.high}}°", 35, 1, c=ORANGE, a="right"), T("↓{{weather.low}}°", 35, 9, c=CYAN, a="right")],
        full=[I("thermo", 1, 4), T("↑{{weather.high}}°", 10, 4, "normal", ORANGE), T("↓{{weather.low}}°", 71, 4, "normal", CYAN, "right")],
        params=[CITY, UNITS], refresh=60))

    out.append(widget(
        "weather.forecast", "Прогноз на сутки", CAT, "График температуры: прошедшие сутки и следующие.", "chart.xyaxis.line",
        third=[T(TEMP, 12, 0, "tiny", TCOLOR, "center"), S("weather.temp.forecast", 0, 7, 24, 9, TCOLOR)],
        half=[I("{{weather.icon}}", 1, 0), T("{{weather.temp}}", 6, 9, "tiny", TCOLOR, "center"), S("weather.temp.forecast", 12, 1, 24, 14, TCOLOR)],
        full=[I("{{weather.icon}}", 1, 0), T(TEMP, 0, 9, c=TCOLOR), S("weather.temp.history", 23, 1, 24, 14, GRAY),
              R(47, 1, 1, 14, DIM), S("weather.temp.forecast", 48, 1, 24, 14, TCOLOR)],
        params=[CITY, UNITS], refresh=60))

    out.append(widget(
        "weather.tomorrow", "Погода завтра", CAT, "Значок и температура на завтра.", "calendar.badge.clock",
        third=[I("{{weather.tomorrowIcon}}", 8, 0), T("{{weather.tomorrowHigh}}°", 12, 9, c=ORANGE, a="center")],
        half=[T("ЗАВТРА", 1, 1, "tiny", GRAY), I("{{weather.tomorrowIcon}}", 27, 0), T("{{weather.tomorrowHigh}}°", 1, 10, "tiny", ORANGE),
              T("{{weather.tomorrowLow}}°", 36, 10, "tiny", CYAN, "right")],
        full=[T("Завтра", 1, 1, c=GRAY), I("{{weather.tomorrowIcon}}", 0, 9), T("{{weather.tomorrowText}}", 9, 9),
              T("{{weather.tomorrowHigh}}°", 71, 1, c=ORANGE, a="right"), T("{{weather.tomorrowLow}}°", 71, 9, c=CYAN, a="right")],
        params=[CITY, UNITS], refresh=60))

    out.append(widget(
        "weather.rain", "Осадки", CAT, "Вероятность осадков сегодня и график на сутки вперёд.", "umbrella",
        third=[I("umbrella", 8, 0), T("{{weather.rain}}%", 12, 9, c=CYAN, a="center")],
        half=[I("umbrella", 1, 0), T("{{weather.rain}}%", 35, 1, c=CYAN, a="right"), B("{{weather.rain}}", 1, 10, 34, 4, CYAN)],
        full=[I("umbrella", 1, 4), T("Осадки", 11, 1, c=GRAY), T("{{weather.rain}}%", 11, 9, c=CYAN),
              S("weather.rain.forecast", 47, 1, 24, 14, CYAN, "bars", min=0, max=100)],
        params=[CITY], refresh=60))

    out.append(widget(
        "weather.wind", "Ветер", CAT, "Скорость ветра и откуда он дует.", "wind",
        third=[T("{{weather.wind}}", 12, 0, "normal", a="center"), T("{{weather.windDir}}", 12, 9, c=CYAN, a="center")],
        half=[I("wind", 1, 0, c=CYAN), T("{{weather.windDir}}", 35, 1, c=CYAN, a="right"), T("{{weather.wind}} м/с", 18, 9, "normal", a="center")],
        full=[I("wind", 1, 4, c=CYAN), T("{{weather.wind}}", 11, 3, "large"), T("м/с", 27, 5, "normal", GRAY), T("{{weather.windDir}}", 70, 4, "normal", CYAN, "right")],
        params=[CITY], refresh=60))

    out.append(widget(
        "weather.uv", "УФ-индекс", CAT, "Самый высокий ультрафиолетовый индекс за день.", "sun.max.trianglebadge.exclamationmark",
        third=[T("УФ {{weather.uv}}", 12, 1, c="{{weather.uvColor}}", a="center"), B("{{weather.uv}}", 1, 10, 22, 4, "{{weather.uvColor}}", max=11)],
        half=[I("sun", 1, 0), T("УФ", 10, 1, c=GRAY), T("{{weather.uv}}", 35, 0, "normal", "{{weather.uvColor}}", "right"),
              B("{{weather.uv}}", 2, 10, 32, 4, "{{weather.uvColor}}", max=11, style="segments", radius=11)],
        full=[I("sun", 1, 4), T("УФ-индекс", 11, 1, c=GRAY), B("{{weather.uv}}", 11, 10, 43, 4, "{{weather.uvColor}}", max=11, style="segments", radius=11),
              T("{{weather.uv}}", 71, 3, "large", "{{weather.uvColor}}", "right")],
        params=[CITY], refresh=300))

    out.append(widget(
        "air.quality", "Качество воздуха", CAT, "Индекс качества воздуха и оценка словом.", "aqi.medium",
        third=[T("AQI", 12, 1, c=GRAY, a="center"), T("{{air.aqi}}", 12, 9, c="{{air.color}}", a="center")],
        half=[I("leaf", 1, 0), T("{{air.aqi}}", 35, 0, "normal", "{{air.color}}", "right"), B("{{air.percent}}", 1, 10, 34, 4, "{{air.color}}")],
        full=[I("leaf", 1, 4), T("Воздух", 11, 1, c=GRAY), T("{{air.text}}", 11, 9, c="{{air.color}}"),
              T("{{air.aqi}}", 71, 3, "large", "{{air.color}}", "right")],
        params=[CITY], alerts=[alert("{{air.aqi}} > 150", "beep2", RED, 7200)], refresh=300))

    out.append(widget(
        "sky.sun", "Восход и закат", CAT, "Когда солнце встаёт и садится, и какая часть дня прошла.", "sunrise",
        third=[T("{{sky.sunrise}}", 12, 2, "tiny", YELLOW, "center"), T("{{sky.sunset}}", 12, 9, "tiny", ORANGE, "center")],
        half=[I("sunrise", 1, 0), T("{{sky.sunrise}}", 35, 1, a="right"), I("sunset", 1, 9), T("{{sky.sunset}}", 35, 9, a="right")],
        full=[I("sunrise", 1, 0), T("{{sky.sunrise}}", 10, 1), I("sunset", 38, 0), T("{{sky.sunset}}", 71, 1, a="right"),
              B("{{sky.sunPercent}}", 1, 11, 70, 3, YELLOW)],
        refresh=60))

    out.append(widget(
        "sky.day", "Долгота дня", CAT, "Сколько длится световой день и на сколько минут он изменился со вчера.", "sun.horizon",
        third=[T("{{sky.dayLength}}", 12, 1, c=YELLOW, a="center"), T("{{sky.dayDelta|sign}}м", 12, 9, "normal", GRAY, "center")],
        half=[T("{{sky.dayLength}}", 18, 0, "normal", YELLOW, "center"), T("{{sky.dayDelta|sign}}мин", 18, 9, "normal", GRAY, "center")],
        full=[I("sun", 1, 4), T("{{sky.dayLength}}", 11, 3, "large", YELLOW), T("{{sky.dayDelta|sign}}м", 71, 4, "normal", GRAY, "right")],
        refresh=300))

    out.append(widget(
        "sky.moon", "Луна", CAT, "Фаза луны и сколько процентов диска освещено.", "moonphase.waxing.gibbous",
        third=[I("{{sky.moonIcon}}", 8, 0), T("{{sky.moonPercent}}%", 12, 9, a="center")],
        half=[I("{{sky.moonIcon}}", 1, 0), T("{{sky.moonPercent}}%", 35, 1, a="right"), T("{{sky.moonShort}}", 0, 9, c=GRAY, a="center", w=36, scroll=True)],
        full=[I("{{sky.moonIcon}}", 2, 4), T("{{sky.moonShort}}", 12, 1), T("{{sky.moonPercent}}%", 71, 1, c=GRAY, a="right"),
              B("{{sky.moonCycle}}", 12, 11, 59, 2, "#C8E6FF")],
        refresh=600))

    out.append(widget(
        "weather.pressure", "Давление и влажность", CAT, "Атмосферное давление в миллиметрах и влажность воздуха.", "barometer",
        third=[T("{{weather.pressure}}", 12, 1, a="center"), T("{{weather.humidity}}%", 12, 9, c=CYAN, a="center")],
        half=[T("{{weather.pressure}}мм", 18, 0, "normal", a="center"), I("drop", 5, 9), T("{{weather.humidity}}%", 13, 9, c=CYAN)],
        full=[I("gauge", 1, 4, c=GRAY), T("{{weather.pressure}}", 10, 3, "large"), T("мм", 32, 5, "normal", GRAY), I("drop", 44, 4),
              T("{{weather.humidity}}%", 71, 5, c=CYAN, a="right")],
        params=[CITY], refresh=300))

    return out
