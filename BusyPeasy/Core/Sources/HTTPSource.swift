import Foundation

/// Any JSON API: the way to show a value that has no source of its own.
///
/// Settings:
/// - `url` — the address (http or https);
/// - `path` — a dot path to the value: `data.items.0.price`, `list[2].name`, `rows.-1.value`, `items.count`. Empty = the whole answer;
/// - `every` — seconds between requests (default 60, at least 10);
/// - `header` — one request header, "Name: value" (for an API that wants the user's own token).
///
/// An answer that is not JSON is shown as text. Widgets with the same `url` share one request.
/// Unlike other sources, a failed first request gives a value that says so ("нет ответа"), because the address is the
/// user's own and they need to see that it does not work; later failures keep the last good value.
final class HTTPSource: DataSource {
    let prefix = "http"
    let title = L("Любой JSON по адресу")
    let interval: TimeInterval = 10
    let paramKeys = ["url", "path", "every", "header"]

    let tokens: [TokenInfo] = [
        TokenInfo("http.value", L("Значение по пути path"), "42"),
        TokenInfo("http.number", L("То же числом (пусто, если это не число)"), "42"),
        TokenInfo("http.short", L("Число коротко, до 5 знаков, или начало текста"), "42"),
        TokenInfo("http.ok", L("1, если значение получено"), "1"),
        TokenInfo("http.status", L("Код ответа сервера"), "200"),
        TokenInfo("http.ms", L("Время ответа, мс"), "180"),
        TokenInfo("http.change", L("На сколько число изменилось с прошлого раза"), "0"),
        TokenInfo("http.color", L("Зелёный при росте числа, красный при падении"), "#8E8E93"),
        TokenInfo("http.value.history", L("История числа (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["http.value.history"] = (0..<72).map { i -> Double in
            let step = Double((i * 7) % 4)
            return 40 + 6 * sin(Double(i) / 6) + step
        }
        return ctx
    }

    private struct Body {
        var json: Any?
        var text: String
        var status: Int
        var ms: Double
        var at: Date
    }
    private var bodies: [String: Body] = [:]
    private var loading: [String: Task<Net.Response?, Never>] = [:]
    private var histories: [String: History] = [:]
    private var lastNumber: [String: Double] = [:]
    private var lastGood: [String: DataContext] = [:]

    func fetch(params: [String: String]) async -> DataContext? {
        let url = (params["url"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let path = params["path"] ?? ""
        guard !url.isEmpty else { return Self.problem(L("нет адреса"), status: 0) }
        guard !Net.isTesting else { return nil }
        let every = max(10, Double(params["every"] ?? "") ?? 60)
        let header = params["header"] ?? ""
        let bodyKey = url + "\n" + header
        let valueKey = bodyKey + "\n" + path

        var fresh = false
        if let hit = bodies[bodyKey], Date().timeIntervalSince(hit.at) < every - 0.5 {
            // young enough: no request
        } else {
            // widgets with the same address share one request; the first one to wake up stores the answer
            let task = loading[bodyKey] ?? Task { await Self.load(url, header: header) }
            loading[bodyKey] = task
            let response = await task.value
            if loading[bodyKey] == task {
                loading[bodyKey] = nil
                if let response {
                    // big answers are cut: this is a 72-pixel screen, not a browser
                    let data = response.data.prefix(2_000_000)
                    bodies[bodyKey] = Body(json: JSONPath.parse(data), text: String(decoding: data.prefix(4000), as: UTF8.self),
                                           status: response.status, ms: response.milliseconds, at: Date())
                    fresh = true
                }
            }
            if response == nil {
                // no answer at all: keep what was shown, or say so when there was nothing
                return lastGood[valueKey] == nil ? Self.problem(L("нет ответа"), status: 0) : nil
            }
        }
        guard let body = bodies[bodyKey] else { return nil }
        guard (200..<300).contains(body.status) else {
            return lastGood[valueKey] == nil ? Self.problem(String(localized: "ошибка \(body.status)"), status: body.status) : nil
        }

        var ctx = Self.extract(json: body.json, text: body.text, path: path)
        ctx.set("http.status", Double(body.status))
        ctx.set("http.ms", body.ms)
        if let number = ctx.numbers["http.number"] {
            var history = histories[valueKey] ?? History()
            if fresh || history.values.isEmpty { history.push(number) }
            histories[valueKey] = history
            ctx.series["http.value.history"] = history.values
            if fresh, let old = lastNumber[valueKey] {
                let change = number - old
                ctx.numbers["http.change"] = change
                ctx.values["http.change"] = (change > 0 ? "+" : "") + Fmt.plain(change)
                ctx.set("http.color", Tint.change(change))
            } else if let previous = lastGood[valueKey] {
                // same answer as before: keep the change that was shown
                ctx.numbers["http.change"] = previous.numbers["http.change"] ?? 0
                ctx.values["http.change"] = previous.values["http.change"] ?? "0"
                ctx.values["http.color"] = previous.values["http.color"] ?? Tint.flat
            }
            if fresh { lastNumber[valueKey] = number }
        }
        if ctx.values["http.ok"] == "1" { lastGood[valueKey] = ctx }
        return ctx
    }

    private nonisolated static func load(_ url: String, header: String) async -> Net.Response? {
        var headers: [String: String] = ["Accept": "application/json, text/plain, */*"]
        let pieces = header.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if pieces.count == 2, !pieces[0].isEmpty { headers[pieces[0]] = pieces[1] }
        return await Net.request(url, headers: headers)
    }

    nonisolated static func problem(_ text: String, status: Int) -> DataContext {
        var ctx = DataContext()
        ctx.set("http.value", text)
        ctx.set("http.number", "")
        ctx.set("http.short", text)
        ctx.set("http.ok", "0")
        ctx.set("http.status", Double(status))
        ctx.set("http.ms", 0)
        ctx.set("http.change", "0")
        ctx.set("http.color", Tint.flat)
        return ctx
    }

    /// The value at `path` of a parsed answer. `text` is the raw body, used when the answer is not JSON.
    nonisolated static func extract(json: Any?, text: String, path: String) -> DataContext {
        var ctx = problem(L("нет значения"), status: 200)
        let found: Any?
        if json == nil {
            // not JSON: the body itself, when no path was asked for
            let plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
            found = JSONPath.steps(path).isEmpty && !plain.isEmpty ? String(plain.prefix(200)) : nil
        } else {
            found = JSONPath.value(json, path)
        }
        guard let value = JSONPath.text(found) else { return ctx }
        let shown = value.replacingOccurrences(of: "\n", with: " ")
        ctx.set("http.value", shown)
        ctx.set("http.ok", "1")
        // lists and objects count as their size; text counts only when it is a plain number
        let number: Double? = (found is [Any] || found is [String: Any]) ? Double(value) : JSONPath.number(found)
        if let number, number.isFinite {
            ctx.numbers["http.number"] = number
            ctx.values["http.number"] = Fmt.plain(number)
            ctx.set("http.short", Fmt.compact(number).replacingOccurrences(of: ".00", with: ""))
        } else {
            ctx.set("http.short", String(shown.prefix(12)))
        }
        return ctx
    }
}
