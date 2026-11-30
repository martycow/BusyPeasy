import Foundation

/// Exchange rate between two currencies. Settings: `from` (default USD), `to` (default RUB).
///
/// Main source: the open "currency-api" data set by Fawaz Ahmed, served by the jsDelivr CDN (free, no key, updated daily,
/// has dated snapshots, so yesterday's rate gives the change). If it does not answer: open.er-api.com (free, no key, no change).
final class FxSource: DataSource {
    let prefix = "fx"
    let title = L("Курс валют")
    let interval: TimeInterval = 3600
    let paramKeys = ["from", "to"]

    let tokens: [TokenInfo] = [
        TokenInfo("fx.rate", L("Курс: сколько второй валюты за одну первую"), "82.26"),
        TokenInfo("fx.short", L("Курс коротко, до 5 знаков"), "82.26"),
        TokenInfo("fx.inverse", L("Обратный курс"), "0.0122"),
        TokenInfo("fx.pair", L("Пара валют"), "USD/RUB"),
        TokenInfo("fx.from", L("Первая валюта"), "USD"),
        TokenInfo("fx.to", L("Вторая валюта"), "RUB"),
        TokenInfo("fx.sign", L("Знак первой валюты"), "$"),
        TokenInfo("fx.change", L("Изменение за день, %"), "0.6"),
        TokenInfo("fx.changeText", L("Изменение со знаком и %"), "+0.6%"),
        TokenInfo("fx.color", L("Зелёный при росте, красный при падении"), Tint.up),
        TokenInfo("fx.arrow", L("Стрелка вверх или вниз"), "↑"),
        TokenInfo("fx.icon", L("Значок тренда"), "trend-up"),
        TokenInfo("fx.date", L("Дата курса"), "29.11"),
    ]

    func fetch(params: [String: String]) async -> DataContext? {
        let from = CryptoSource.clean(params["from"], fallback: "usd")
        let to = CryptoSource.clean(params["to"], fallback: "rub")
        let base = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@"
        let file = "/v1/currencies/\(Net.escape(from)).min.json"
        if let data = await Net.get(base + "latest" + file), let today = Self.parseDated(data, from: from, to: to) {
            var previous: Double?
            if let day = Self.dayBefore(today.date), let old = await Net.get(base + day + file) {
                previous = Self.parseDated(old, from: from, to: to)?.rate
            }
            return Self.context(from: from, to: to, rate: today.rate, previous: previous, date: today.date)
        }
        if let data = await Net.get("https://open.er-api.com/v6/latest/\(Net.escape(from.uppercased()))"), let rate = Self.parseOpenER(data, to: to) {
            return Self.context(from: from, to: to, rate: rate, previous: nil, date: "")
        }
        return nil
    }

    /// currency-api: `{"date":"2026-11-29","usd":{"eur":0.9134,"rub":82.26,…}}`.
    nonisolated static func parseDated(_ data: Data, from: String, to: String) -> (rate: Double, date: String)? {
        let json = JSONPath.parse(data) as? [String: Any]
        guard let rates = json?[from.lowercased()] as? [String: Any], let rate = JSONPath.number(rates[to.lowercased()]), rate > 0 else { return nil }
        return (rate, json?["date"] as? String ?? "")
    }

    /// open.er-api.com: `{"result":"success","base_code":"USD","rates":{"EUR":0.9143,…}}`.
    nonisolated static func parseOpenER(_ data: Data, to: String) -> Double? {
        let json = JSONPath.parse(data) as? [String: Any]
        guard json?["result"] as? String == "success", let rates = json?["rates"] as? [String: Any],
              let rate = JSONPath.number(rates[to.uppercased()]), rate > 0 else { return nil }
        return rate
    }

    /// "2026-11-29" → "2026-11-28".
    nonisolated static func dayBefore(_ date: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: date) else { return nil }
        return f.string(from: d.addingTimeInterval(-86400))
    }

    nonisolated static func context(from: String, to: String, rate: Double, previous: Double?, date: String) -> DataContext {
        var ctx = DataContext()
        func rateText(_ v: Double) -> String { v >= 10 ? String(format: "%.2f", v) : String(format: "%.4f", v) }
        ctx.numbers["fx.rate"] = rate
        ctx.values["fx.rate"] = rateText(rate)
        ctx.set("fx.short", Fmt.compact(rate))
        ctx.numbers["fx.inverse"] = 1 / rate
        ctx.values["fx.inverse"] = rateText(1 / rate)
        ctx.set("fx.pair", from.uppercased() + "/" + to.uppercased())
        ctx.set("fx.from", from.uppercased())
        ctx.set("fx.to", to.uppercased())
        ctx.set("fx.sign", CryptoSource.sign(from))
        let change = previous.map { $0 > 0 ? (rate - $0) / $0 * 100 : 0 } ?? 0
        ctx.numbers["fx.change"] = change
        ctx.values["fx.change"] = String(format: "%.1f", change)
        ctx.set("fx.changeText", previous == nil ? "" : Fmt.percent(change))
        ctx.set("fx.color", Tint.change(change))
        ctx.set("fx.arrow", change > 0.005 ? "↑" : (change < -0.005 ? "↓" : "="))
        ctx.set("fx.icon", change >= 0 ? "trend-up" : "trend-down")
        // "2026-11-29" → "29.11"
        let parts = date.split(separator: "-")
        ctx.set("fx.date", parts.count == 3 ? "\(parts[2]).\(parts[1])" : "")
        return ctx
    }
}
