import EventKit
import Foundation

/// Calendar and reminders through EventKit.
///
/// macOS asks for access to the calendar the first time a widget needs it. Reminders are asked for only by widgets that
/// have the setting `reminders` = 1, so a "next meeting" widget does not bring up a second question.
/// Without access every text value says "нет доступа" and `cal.ok` is 0.
final class CalendarSource: DataSource {
    let prefix = "cal"
    let title = L("Календарь и напоминания")
    let interval: TimeInterval = 30
    let paramKeys = ["reminders"]

    let tokens: [TokenInfo] = [
        TokenInfo("cal.title", L("Название ближайшего события"), L("Созвон с командой")),
        TokenInfo("cal.time", L("Когда оно начнётся, чч:мм"), "14:30"),
        TokenInfo("cal.in", L("Сколько минут до него"), "25"),
        TokenInfo("cal.inText", L("Сколько до него, словами"), L("25м")),
        TokenInfo("cal.day", L("сегодня, завтра или дата"), L("сегодня")),
        TokenInfo("cal.has", L("1, если впереди есть событие"), "1"),
        TokenInfo("cal.soon", L("1, если до события 15 минут или меньше"), "0"),
        TokenInfo("cal.color", L("Цвет календаря ближайшего события"), "#FF9500"),
        TokenInfo("cal.now", L("1, если сейчас идёт событие"), "0"),
        TokenInfo("cal.nowTitle", L("Название события, которое идёт сейчас"), L("Планёрка")),
        TokenInfo("cal.nowLeft", L("Сколько минут до конца события"), "12"),
        TokenInfo("cal.nowPercent", L("Сколько процентов события прошло"), "60"),
        TokenInfo("cal.today", L("Сколько событий ещё будет сегодня"), "3"),
        TokenInfo("cal.reminders", L("Сколько незавершённых напоминаний"), "4"),
        TokenInfo("cal.remindersToday", L("Сколько напоминаний на сегодня и просроченных"), "2"),
        TokenInfo("cal.ok", L("1, если есть доступ к календарю"), "1"),
        TokenInfo("cal.status", L("«ок» или почему нет данных (нет доступа)"), L("ок")),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens { ctx.set(t.key, t.sample) }
        return ctx
    }

    private let store = EKEventStore()

    /// A calendar event reduced to what the widgets need, so the math can be tested without EventKit.
    nonisolated struct Item: Sendable, Equatable {
        var title: String
        var start: Date
        var end: Date
        var color = "#FF9500"
    }

    func fetch(params: [String: String]) async -> DataContext? {
        guard !Net.isTesting else { return nil }
        var status = EKEventStore.authorizationStatus(for: .event)
        if status == .notDetermined {
            _ = try? await store.requestFullAccessToEvents()
            status = EKEventStore.authorizationStatus(for: .event)
        }
        guard status == .fullAccess else { return Self.noAccess() }

        let now = Date()
        let calendar = Calendar.current
        let from = now.addingTimeInterval(-12 * 3600)
        let to = calendar.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(7 * 86400)
        let events = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
        let items = events.filter { !$0.isAllDay && $0.status != .canceled }.map { event in
            Item(title: event.title ?? "", start: event.startDate, end: event.endDate, color: Self.hex(event.calendar?.cgColor))
        }
        var ctx = Self.context(items, now: now, calendar: calendar)

        // Reminders only for widgets that show them.
        let wantsReminders = Template.condition(params["reminders"] ?? "", DataContext())
        var reminders = EKEventStore.authorizationStatus(for: .reminder)
        if wantsReminders, reminders == .notDetermined {
            _ = try? await store.requestFullAccessToReminders()
            reminders = EKEventStore.authorizationStatus(for: .reminder)
        }
        if reminders == .fullAccess {
            let endOfToday = calendar.startOfDay(for: now).addingTimeInterval(86400)
            let counts = await Self.openReminders(in: store, dueBefore: endOfToday)
            ctx.set("cal.reminders", Double(counts.all))
            ctx.set("cal.remindersToday", Double(counts.due))
        } else {
            ctx.set("cal.reminders", 0)
            ctx.set("cal.remindersToday", 0)
            if wantsReminders { ctx.set("cal.status", L("нет доступа")) }
        }
        return ctx
    }

    /// Not on the main actor: EventKit calls the completion block on its own queue.
    private nonisolated static func openReminders(in store: EKEventStore, dueBefore limit: Date) async -> (all: Int, due: Int) {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                let list = found ?? []
                let due = list.filter { reminder in
                    guard let date = reminder.dueDateComponents.flatMap({ Calendar.current.date(from: $0) }) else { return false }
                    return date < limit
                }.count
                continuation.resume(returning: (list.count, due))
            }
        }
    }

    private static func hex(_ color: CGColor?) -> String {
        guard let c = color?.converted(to: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)?.components,
              c.count >= 3 else { return "#FF9500" }
        return RGBA(UInt8(max(0, min(1, c[0])) * 255), UInt8(max(0, min(1, c[1])) * 255), UInt8(max(0, min(1, c[2])) * 255)).hex
    }

    nonisolated static func noAccess() -> DataContext {
        var ctx = DataContext()
        ctx.set("cal.title", L("нет доступа"))
        ctx.set("cal.time", "--:--")
        ctx.set("cal.in", "")
        ctx.set("cal.inText", "")
        ctx.set("cal.day", "")
        ctx.set("cal.has", "0")
        ctx.set("cal.soon", "0")
        ctx.set("cal.color", "#8E8E93")
        ctx.set("cal.now", "0")
        ctx.set("cal.nowTitle", "")
        ctx.set("cal.nowLeft", "")
        ctx.set("cal.nowPercent", 0)
        ctx.set("cal.today", 0)
        ctx.set("cal.reminders", 0)
        ctx.set("cal.remindersToday", 0)
        ctx.set("cal.ok", "0")
        ctx.set("cal.status", L("нет доступа"))
        return ctx
    }

    /// The values for a list of events at the moment `now`.
    nonisolated static func context(_ items: [Item], now: Date, calendar: Calendar = .current) -> DataContext {
        var ctx = DataContext()
        let sorted = items.sorted { $0.start < $1.start }
        let current = sorted.last { $0.start <= now && $0.end > now }
        let next = sorted.first { $0.start > now }
        ctx.set("cal.ok", "1")
        ctx.set("cal.status", L("ок"))

        if let next {
            let minutes = Int((next.start.timeIntervalSince(now) / 60).rounded(.up))
            ctx.set("cal.title", next.title)
            ctx.set("cal.time", Fmt.hhmm(next.start, zone: calendar.timeZone))
            ctx.set("cal.in", Double(minutes))
            ctx.set("cal.inText", Fmt.duration(minutes: minutes))
            ctx.set("cal.day", dayName(next.start, now: now, calendar: calendar))
            ctx.set("cal.has", "1")
            ctx.set("cal.soon", minutes <= 15 ? "1" : "0")
            ctx.set("cal.color", next.color)
        } else {
            ctx.set("cal.title", L("Событий нет"))
            ctx.set("cal.time", "--:--")
            ctx.set("cal.in", "")
            ctx.set("cal.inText", "")
            ctx.set("cal.day", "")
            ctx.set("cal.has", "0")
            ctx.set("cal.soon", "0")
            ctx.set("cal.color", "#8E8E93")
        }

        if let current {
            let total = current.end.timeIntervalSince(current.start)
            ctx.set("cal.now", "1")
            ctx.set("cal.nowTitle", current.title)
            ctx.set("cal.nowLeft", Double(Int((current.end.timeIntervalSince(now) / 60).rounded(.up))))
            ctx.set("cal.nowPercent", total > 0 ? now.timeIntervalSince(current.start) / total * 100 : 0)
        } else {
            ctx.set("cal.now", "0")
            ctx.set("cal.nowTitle", "")
            ctx.set("cal.nowLeft", "")
            ctx.set("cal.nowPercent", 0)
        }

        let endOfToday = calendar.startOfDay(for: now).addingTimeInterval(86400)
        ctx.set("cal.today", Double(sorted.filter { $0.start > now && $0.start < endOfToday }.count))
        ctx.set("cal.reminders", 0)
        ctx.set("cal.remindersToday", 0)
        return ctx
    }

    nonisolated static func dayName(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return L("сегодня") }
        if days == 1 { return L("завтра") }
        let c = calendar.dateComponents([.day, .month], from: date)
        return String(format: "%02d.%02d", c.day ?? 1, c.month ?? 1)
    }
}
