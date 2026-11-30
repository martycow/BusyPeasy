import Foundation

/// Countdown to a date, and count-up after it.
///
/// Settings: `date` — the target, ISO: "2027-01-01", "2027-01-01 18:30", "2027-01-01T18:30:00+03:00".
/// Empty = the next New Year. `start` — where the progress bar begins (same format); empty = January 1 of the target's
/// year for a date later in that year, otherwise one year before the target.
final class CountSource: DataSource {
    let prefix = "count"
    let title = L("Обратный отсчёт")
    let paramKeys = ["date", "start"]

    let tokens: [TokenInfo] = [
        TokenInfo("count.days", L("Осталось дней (целых)"), "32"),
        TokenInfo("count.hours", L("Часы сверх дней"), "05"),
        TokenInfo("count.minutes", L("Минуты сверх часов"), "38"),
        TokenInfo("count.seconds", L("Секунды сверх минут"), "12"),
        TokenInfo("count.text", L("Осталось: дд:чч:мм"), "32:05:38"),
        TokenInfo("count.clock", L("Осталось: чч:мм:сс (часы не ограничены)"), "773:38:12"),
        TokenInfo("count.short", L("Осталось коротко: 32д, 5ч, 38м или 12с"), L("32д")),
        TokenInfo("count.daysWord", L("Слово «день» в нужной форме"), L("дня")),
        TokenInfo("count.totalHours", L("Осталось всего часов"), "773"),
        TokenInfo("count.totalMinutes", L("Осталось всего минут"), "46418"),
        TokenInfo("count.weeks", L("Осталось недель"), "4"),
        TokenInfo("count.percent", L("Сколько процентов пути от начала до даты пройдено"), "91"),
        TokenInfo("count.done", L("1, когда дата наступила"), "0"),
        TokenInfo("count.since", L("Сколько дней прошло после даты"), "0"),
        TokenInfo("count.date", L("Дата цели, дд.мм"), "01.01"),
        TokenInfo("count.ok", L("1, если дата понятна"), "1"),
    ]

    func now(params: [String: String]) -> DataContext? {
        Self.context(now: Date(), date: params["date"], start: params["start"], zone: .current)
    }

    /// "2027-01-01", "2027-01-01 18:30", "2027-01-01T18:30:00", with an optional zone ("Z", "+03:00"); also "01.01.2027".
    nonisolated static func parseDate(_ text: String?, zone: TimeZone = .current) -> Date? {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: t) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.isLenient = false
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "dd.MM.yyyy HH:mm", "dd.MM.yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        return nil
    }

    nonisolated static func nextNewYear(after now: Date, zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
    }

    nonisolated static func context(now: Date, date: String?, start: String?, zone: TimeZone) -> DataContext {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let wanted = (date ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = parseDate(wanted, zone: zone)
        let target = parsed ?? nextNewYear(after: now, zone: zone)

        var ctx = DataContext()
        ctx.set("count.ok", wanted.isEmpty || parsed != nil ? "1" : "0")
        let left = target.timeIntervalSince(now)
        let done = left <= 0
        let s = Int(abs(left))
        let days = s / 86400, hours = s % 86400 / 3600, minutes = s % 3600 / 60, seconds = s % 60
        func two(_ v: Int) -> String { String(format: "%02d", v) }
        // After the date everything counts up, so "days" becomes "days since".
        ctx.set("count.days", Double(done ? 0 : days))
        ctx.numbers["count.hours"] = Double(done ? 0 : hours); ctx.values["count.hours"] = two(done ? 0 : hours)
        ctx.numbers["count.minutes"] = Double(done ? 0 : minutes); ctx.values["count.minutes"] = two(done ? 0 : minutes)
        ctx.numbers["count.seconds"] = Double(done ? 0 : seconds); ctx.values["count.seconds"] = two(done ? 0 : seconds)
        ctx.set("count.text", done ? "00:00:00" : "\(two(days)):\(two(hours)):\(two(minutes))")
        ctx.set("count.clock", done ? "00:00:00" : "\(two(s / 3600)):\(two(minutes)):\(two(seconds))")
        let short: String
        if done { short = "0" }
        else if days > 0 { short = String(localized: "\(days)д") }
        else if hours > 0 { short = String(localized: "\(hours)ч") }
        else if minutes > 0 { short = String(localized: "\(minutes)м") }
        else { short = String(localized: "\(seconds)с") }
        ctx.set("count.short", short)
        ctx.set("count.daysWord", Fmt.plural(done ? 0 : days, L("день"), L("дня"), L("дней")))
        ctx.set("count.totalHours", Double(done ? 0 : s / 3600))
        ctx.set("count.totalMinutes", Double(done ? 0 : s / 60))
        ctx.set("count.weeks", Double(done ? 0 : days / 7))
        ctx.set("count.done", done ? "1" : "0")
        ctx.set("count.since", Double(done ? days : 0))
        let c = calendar.dateComponents([.day, .month, .year], from: target)
        ctx.set("count.date", "\(two(c.day ?? 1)).\(two(c.month ?? 1))")

        // Progress from the start to the target.
        var begin = parseDate(start, zone: zone)
        if begin == nil {
            let startOfYear = calendar.date(from: DateComponents(year: c.year, month: 1, day: 1)) ?? target
            // a target on January 1 would make an empty span: count the whole year before it
            begin = target.timeIntervalSince(startOfYear) > 86400 ? startOfYear : calendar.date(byAdding: .year, value: -1, to: target)
        }
        if let begin, target > begin {
            ctx.set("count.percent", max(0, min(100, now.timeIntervalSince(begin) / target.timeIntervalSince(begin) * 100)))
        } else {
            ctx.set("count.percent", done ? 100 : 0)
        }
        return ctx
    }
}
