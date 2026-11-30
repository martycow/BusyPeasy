from lib import *  # noqa: F401,F403

CAT = "Сеть"
NC = "{{net.color}}"


def widgets():
    out = []

    out.append(widget(
        "net.ping", "Пинг", CAT, "Отклик интернета в миллисекундах с графиком. Сообщит, если связь пропала.", "wave.3.right",
        third=[I("{{net.icon}}", 0, 0, c=NC), T("{{net.ping}}", 24, 1, "tiny", a="right"), S("net.ping.history", 1, 9, 22, 7, NC)],
        half=[I("{{net.icon}}", 1, 0, c=NC), T("{{net.ping}}", 35, 0, a="right"), S("net.ping.history", 1, 9, 34, 7, NC)],
        full=[I("{{net.icon}}", 1, 0, c=NC), T("Пинг", 10, 0, c=GRAY), T("{{net.ping}} мс", 71, 0, "normal", a="right"), S("net.ping.history", 0, 9, 72, 7, NC)],
        params=[P("host", "Какой адрес проверять", "1.1.1.1")],
        alerts=[alert("{{net.online}} == 0", "fail", RED, 300)], refresh=2))

    out.append(widget(
        "net.status", "Интернет", CAT, "Есть ли интернет, оценка связи и тип подключения.", "network",
        third=[I("{{net.icon}}", 8, 0, c=NC), B("{{net.level}}", 2, 10, 20, 4, NC, max=4, style="segments", radius=4)],
        half=[I("{{net.icon}}", 1, 0, c=NC), B("{{net.level}}", 12, 2, 23, 4, NC, max=4, style="segments", radius=4),
              T("{{net.quality|upper}}", 18, 10, "tiny", NC, "center")],
        full=[I("{{net.icon}}", 2, 4, c=NC), T("{{net.quality}}", 12, 0, "normal", NC), T("{{net.type}}", 12, 9, c=GRAY),
              B("{{net.level}}", 64, 1, 6, 14, NC, max=4, style="v")],
        alerts=[alert("{{net.online}} == 0", "fail", RED, 300)], refresh=2))

    out.append(widget(
        "net.ip", "IP-адреса", CAT, "Внешний адрес в интернете и адрес Mac в домашней сети.", "number",
        third=[T("{{net.ip}}", 0, 1, "tiny", w=24, scroll=True), T("{{sys.ip}}", 0, 9, "tiny", GRAY, w=24, scroll=True)],
        half=[T("{{net.ip}}", 0, 1, "tiny", w=36, scroll=True), T("{{sys.ip}}", 0, 9, "tiny", GRAY, w=36, scroll=True)],
        full=[T("WAN", 0, 1, "tiny", CYAN), T("{{net.ip}}", 72, 1, "tiny", a="right"), T("LAN", 0, 9, "tiny", GRAY), T("{{sys.ip}}", 72, 9, "tiny", GRAY, "right")],
        refresh=10))

    out.append(widget(
        "net.speed", "Скорость загрузки", CAT, "Скорость, с которой Mac сейчас скачивает, и её график.", "arrow.down.circle",
        third=[T("{{sys.down}}", 12, 1, "tiny", GREEN, "center"), S("sys.down.history", 0, 9, 24, 7, GREEN, min=0)],
        half=[T("{{sys.down}}", 18, 0, "normal", GREEN, "center"), S("sys.down.history", 0, 10, 36, 6, GREEN, min=0)],
        full=[T("↓", 1, 3, "large", GREEN), T("{{sys.down}}", 10, 3, "large"), S("sys.down.history", 54, 2, 18, 12, GREEN, min=0)],
        refresh=1))

    out.append(widget(
        "http.value", "Число из интернета", CAT, "Любое значение из любого JSON-адреса: укажите адрес и путь к значению.", "curlybraces",
        third=[T("{{param.label}}", 0, 1, c=GRAY, w=24, a="center", scroll=True), T("{{http.short}}", 12, 9, c="{{param.color}}", a="center")],
        half=[T("{{param.label}}", 0, 1, c=GRAY, w=36, a="center", scroll=True), T("{{http.short}}", 18, 8, "normal", "{{param.color}}", "center")],
        full=[T("{{param.label}}", 1, 0, c=GRAY, w=70, scroll=True), T("{{http.short}}", 1, 8, "normal", "{{param.color}}"),
              S("http.value.history", 36, 9, 36, 7, "{{http.color}}")],
        params=[P("url", "Адрес (отдаёт JSON)", "https://api.github.com/repos/apple/swift"), P("path", "Путь к значению (data.items.0.price)", "stargazers_count"),
                P("label", "Подпись", "Swift"), P("every", "Как часто спрашивать, секунд", "600", "number"), color_param()],
        refresh=5))

    ok, bad = "{{http.ok}} == 1", "{{http.ok}} == 0"
    out.append(widget(
        "http.site", "Работает ли сайт", CAT, "Проверяет адрес и показывает, отвечает ли он и за сколько миллисекунд.", "checkmark.icloud",
        third=[I("check", 8, 0, vis=ok), I("cross", 8, 0, vis=bad), T("{{http.ms}}", 12, 9, c=GRAY, a="center")],
        half=[I("check", 1, 4, vis=ok), I("cross", 1, 4, vis=bad), T("OK", 35, 3, "large", GREEN, "right", vis=ok), T("НЕТ", 35, 3, "large", RED, "right", vis=bad)],
        full=[I("check", 1, 4, vis=ok), I("cross", 1, 4, vis=bad), T("{{param.label}}", 11, 0, w=37, scroll=True), T("{{http.ms}} мс", 11, 9, c=GRAY),
              T("OK", 71, 3, "large", GREEN, "right", vis=ok), T("НЕТ", 71, 3, "large", RED, "right", vis=bad)],
        params=[P("url", "Адрес сайта", "https://www.apple.com"), P("label", "Подпись", "Apple"), P("every", "Как часто проверять, секунд", "120", "number")],
        alerts=[alert(bad, "fail", RED, 900)], refresh=5))

    out.append(widget(
        "rss.headline", "Новости", CAT, "Свежий заголовок из ленты новостей (RSS) бегущей строкой.", "newspaper",
        third=[T("{{rss.title}}", 0, 5, c="{{param.color}}", w=24, scroll=True)],
        half=[T("{{rss.title}}", 0, 4, "normal", "{{param.color}}", w=36, scroll=True)],
        full=[I("rss", 1, 0), T("{{rss.feed|trunc:8}}", 10, 0, c=GRAY), T("{{rss.age}}", 71, 0, c=GRAY, a="right"),
              T("{{rss.title}}", 0, 8, "normal", "{{param.color}}", w=72, scroll=True)],
        params=[P("url", "Адрес ленты RSS", "https://nplus1.ru/rss"), color_param()], refresh=60))

    return out
