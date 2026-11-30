import Foundation

/// Clock and calendar values. The widget setting `tz` (for example "Europe/Berlin") gives another city's time.
final class TimeSource: DataSource {
    let prefix = "time"
    let title = L("Время и дата")
    let paramKeys = ["tz"]

    let tokens: [TokenInfo] = [
        TokenInfo("time.HH", L("Часы, 24-часовой формат"), "18"),
        TokenInfo("time.hh", L("Часы, 12-часовой формат"), "06"),
        TokenInfo("time.h", L("Часы без нуля впереди"), "6"),
        TokenInfo("time.mm", L("Минуты"), "42"),
        TokenInfo("time.ss", L("Секунды"), "07"),
        TokenInfo("time.ampm", L("AM или PM"), "PM"),
        TokenInfo("time.colon", L("Двоеточие, которое мигает раз в секунду"), ":"),
        TokenInfo("time.day", L("Число месяца"), "29"),
        TokenInfo("time.month", L("Номер месяца"), "11"),
        TokenInfo("time.year", L("Год"), "2026"),
        TokenInfo("time.yy", L("Год, две цифры"), "26"),
        TokenInfo("time.weekday", L("День недели коротко"), L("Вс")),
        TokenInfo("time.weekdayFull", L("День недели"), L("Воскресенье")),
        TokenInfo("time.weekdayEn", L("День недели по-английски"), "Sun"),
        TokenInfo("time.monthName", L("Месяц коротко"), L("ноя")),
        TokenInfo("time.monthFull", L("Месяц"), L("ноября")),
        TokenInfo("time.monthEn", L("Месяц по-английски"), "Nov"),
        TokenInfo("time.week", L("Номер недели"), "48"),
        TokenInfo("time.dayOfYear", L("День года"), "333"),
        TokenInfo("time.dayPercent", L("Сколько процентов дня прошло"), "78"),
        TokenInfo("time.weekPercent", L("Сколько процентов недели прошло"), "96"),
        TokenInfo("time.monthPercent", L("Сколько процентов месяца прошло"), "97"),
        TokenInfo("time.yearPercent", L("Сколько процентов года прошло"), "91"),
        TokenInfo("time.unix", L("Секунды с 1970 года"), "1795919000"),
        TokenInfo("time.zone", L("Сокращение часового пояса"), "PST"),
        TokenInfo("time.city", L("Город из настройки tz"), "Berlin"),
        TokenInfo("time.partOfDay", L("Утро, день, вечер или ночь"), L("вечер")),
        TokenInfo("time.isNight", L("1 ночью (22:00–06:59), иначе 0"), "0"),
        TokenInfo("time.binH", L("Часы в двоичном виде"), "10010"),
        TokenInfo("time.binM", L("Минуты в двоичном виде"), "101010"),
        TokenInfo("time.hex", L("Время как цвет #HHMMSS"), "#184207"),
    ]

    private static let weekdaysShort = [L("Вс"), L("Пн"), L("Вт"), L("Ср"), L("Чт"), L("Пт"), L("Сб")]
    private static let weekdaysFull = [L("Воскресенье"), L("Понедельник"), L("Вторник"), L("Среда"), L("Четверг"), L("Пятница"), L("Суббота")]
    private static let weekdaysEn = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let monthsShort = [L("янв"), L("фев"), L("мар"), L("апр"), L("май"), L("июн"), L("июл"), L("авг"), L("сен"), L("окт"), L("ноя"), L("дек")]
    private static let monthsFull = [L("января"), L("февраля"), L("марта"), L("апреля"), L("мая"), L("июня"), L("июля"), L("августа"), L("сентября"), L("октября"), L("ноября"), L("декабря")]
    private static let monthsEn = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    func now(params: [String: String]) -> DataContext? {
        Self.context(at: Date(), tz: params["tz"])
    }

    var sample: DataContext { Self.context(at: Date(), tz: nil) }

    static func context(at date: Date, tz: String?) -> DataContext {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        var zone = TimeZone.current
        if let tz, !tz.isEmpty, let custom = TimeZone(identifier: tz) ?? TimeZone(abbreviation: tz) { zone = custom }
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday, .weekOfYear], from: date)
        let h = c.hour ?? 0, m = c.minute ?? 0, s = c.second ?? 0
        let weekday = (c.weekday ?? 1) - 1
        let month = (c.month ?? 1) - 1
        var ctx = DataContext()
        func two(_ v: Int) -> String { String(format: "%02d", v) }
        ctx.numbers["time.HH"] = Double(h); ctx.values["time.HH"] = two(h)
        let h12 = h % 12 == 0 ? 12 : h % 12
        ctx.numbers["time.hh"] = Double(h12); ctx.values["time.hh"] = two(h12)
        ctx.set("time.h", Double(h))
        ctx.numbers["time.mm"] = Double(m); ctx.values["time.mm"] = two(m)
        ctx.numbers["time.ss"] = Double(s); ctx.values["time.ss"] = two(s)
        ctx.set("time.ampm", h < 12 ? "AM" : "PM")
        ctx.set("time.colon", s % 2 == 0 ? ":" : " ")
        ctx.set("time.day", Double(c.day ?? 1))
        ctx.numbers["time.month"] = Double(month + 1); ctx.values["time.month"] = two(month + 1)
        ctx.set("time.year", Double(c.year ?? 2026))
        ctx.set("time.yy", two((c.year ?? 2026) % 100))
        ctx.set("time.weekday", weekdaysShort[weekday])
        ctx.set("time.weekdayFull", weekdaysFull[weekday])
        ctx.set("time.weekdayEn", weekdaysEn[weekday])
        ctx.numbers["time.weekdayNumber"] = Double(weekday == 0 ? 7 : weekday)
        ctx.set("time.monthName", monthsShort[month])
        ctx.set("time.monthFull", monthsFull[month])
        ctx.set("time.monthEn", monthsEn[month])
        ctx.set("time.week", Double(c.weekOfYear ?? 1))
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        ctx.set("time.dayOfYear", Double(dayOfYear))
        let secondsOfDay = Double(h * 3600 + m * 60 + s)
        ctx.set("time.dayPercent", secondsOfDay / 864)
        let mondayBased = Double(weekday == 0 ? 6 : weekday - 1)
        ctx.set("time.weekPercent", (mondayBased * 86400 + secondsOfDay) / (7 * 864))
        let daysInMonth = Double(calendar.range(of: .day, in: .month, for: date)?.count ?? 30)
        ctx.set("time.monthPercent", (Double((c.day ?? 1) - 1) * 86400 + secondsOfDay) / (daysInMonth * 864))
        let daysInYear = Double(calendar.range(of: .day, in: .year, for: date)?.count ?? 365)
        ctx.set("time.yearPercent", (Double(dayOfYear - 1) * 86400 + secondsOfDay) / (daysInYear * 864))
        ctx.set("time.unix", Double(Int(date.timeIntervalSince1970)))
        ctx.set("time.zone", zone.abbreviation(for: date) ?? "")
        ctx.set("time.city", zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "")
        let part: String
        switch h {
        case 5..<12: part = L("утро")
        case 12..<17: part = L("день")
        case 17..<23: part = L("вечер")
        default: part = L("ночь")
        }
        ctx.set("time.partOfDay", part)
        ctx.set("time.isNight", h >= 22 || h < 7 ? "1" : "0")
        ctx.set("time.binH", String(h, radix: 2))
        ctx.set("time.binM", String(m, radix: 2))
        ctx.set("time.hex", "#" + two(h) + two(m) + two(s))
        // sub-second phase for smooth second hands and animations
        ctx.numbers["time.fraction"] = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
        return ctx
    }
}
