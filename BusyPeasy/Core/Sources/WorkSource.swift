import Foundation

/// Progress of the working day. Settings: `from` (default 09:00) and `to` (default 18:00), as "чч:мм".
/// A day that ends after midnight works too ("22:00" → "06:00").
final class WorkSource: DataSource {
    let prefix = "work"
    let title = L("Рабочий день")
    let paramKeys = ["from", "to"]

    let tokens: [TokenInfo] = [
        TokenInfo("work.percent", L("Сколько процентов рабочего дня прошло"), "62"),
        TokenInfo("work.on", L("1 в рабочее время"), "1"),
        TokenInfo("work.state", L("работа, рано или отдых"), L("работа")),
        TokenInfo("work.left", L("Осталось до конца, ч:мм"), "3:25"),
        TokenInfo("work.leftText", L("Осталось до конца, словами"), L("3ч 25м")),
        TokenInfo("work.passed", L("Прошло с начала, ч:мм"), "5:35"),
        TokenInfo("work.untilStart", L("Сколько до начала рабочего дня"), L("0м")),
        TokenInfo("work.start", L("Начало рабочего дня"), "09:00"),
        TokenInfo("work.end", L("Конец рабочего дня"), "18:00"),
        TokenInfo("work.color", L("Цвет: от зелёного утром к красному к концу дня"), "#FFD60A"),
    ]

    func now(params: [String: String]) -> DataContext? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.hour, .minute, .second], from: Date())
        return Self.context(secondOfDay: (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0), from: params["from"], to: params["to"])
    }

    /// "9", "9:30", "09.30" → minutes from midnight.
    nonisolated static func minutes(_ text: String?, fallback: Int) -> Int {
        let parts = (text ?? "").split(whereSeparator: { $0 == ":" || $0 == "." || $0 == " " }).compactMap { Int($0) }
        guard let h = parts.first, (0...24).contains(h) else { return fallback }
        let m = parts.count > 1 ? parts[1] : 0
        return min(24 * 60, h * 60 + ((0..<60).contains(m) ? m : 0))
    }

    nonisolated static func context(secondOfDay: Int, from: String?, to: String?) -> DataContext {
        let start = minutes(from, fallback: 9 * 60)
        var end = minutes(to, fallback: 18 * 60)
        if end <= start { end += 24 * 60 }   // a night shift
        var now = Double(secondOfDay) / 60
        // after midnight inside a night shift, "now" belongs to the shift that started yesterday
        if now < Double(start), now + 1440 < Double(end) { now += 1440 }
        let length = Double(end - start)
        let on = now >= Double(start) && now < Double(end)
        let passed = max(0, min(length, now - Double(start)))
        let left = on ? length - passed : 0
        var ctx = DataContext()
        func clock(_ m: Double) -> String { String(format: "%d:%02d", Int(m) / 60, Int(m) % 60) }
        func time(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }
        ctx.set("work.percent", length > 0 ? passed / length * 100 : 0)
        ctx.set("work.on", on ? "1" : "0")
        ctx.set("work.state", on ? L("работа") : (now < Double(start) ? L("рано") : L("отдых")))
        ctx.set("work.left", clock(left.rounded(.up)))
        ctx.set("work.leftText", Fmt.duration(minutes: Int(left.rounded(.up))))
        ctx.set("work.passed", clock(passed))
        let untilStart = now < Double(start) ? Double(start) - now : Double(start) + 1440 - now
        ctx.set("work.untilStart", on ? L("0м") : Fmt.duration(minutes: Int(untilStart.rounded(.up))))
        ctx.set("work.start", time(start))
        ctx.set("work.end", time(end))
        ctx.set("work.color", on ? RGBA.ramp(passed / max(1, length)).hex : "#8E8E93")
        return ctx
    }
}
