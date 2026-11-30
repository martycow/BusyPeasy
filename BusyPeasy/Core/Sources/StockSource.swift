import Foundation

/// Quote for a ticker. Setting: `symbol` (default AAPL; Yahoo symbols such as "MSFT", "^GSPC", "SBER.ME", "EURUSD=X").
///
/// UNOFFICIAL ENDPOINT: this reads Yahoo Finance's chart endpoint (`query1.finance.yahoo.com/v8/finance/chart`), the one
/// the Yahoo web pages use. It needs no key, but Yahoo does not document or promise it: it may change, slow down or stop.
/// When it stops answering, the widget keeps its last values. Quotes may be delayed by 15 minutes or more.
final class StockSource: DataSource {
    let prefix = "stock"
    let title = L("Акции")
    let interval: TimeInterval = 300
    let paramKeys = ["symbol"]

    let tokens: [TokenInfo] = [
        TokenInfo("stock.symbol", L("Тикер"), "AAPL"),
        TokenInfo("stock.name", L("Название компании"), "Apple Inc."),
        TokenInfo("stock.price", L("Цена"), "358.54"),
        TokenInfo("stock.short", L("Цена коротко, до 5 знаков"), "358.5"),
        TokenInfo("stock.change", L("Изменение за день, %"), "0.8"),
        TokenInfo("stock.changeText", L("Изменение со знаком и %"), "+0.8%"),
        TokenInfo("stock.changeAbs", L("Изменение за день в валюте"), "+2.96"),
        TokenInfo("stock.color", L("Зелёный при росте, красный при падении"), Tint.up),
        TokenInfo("stock.arrow", L("Стрелка вверх или вниз"), "↑"),
        TokenInfo("stock.icon", L("Значок тренда"), "trend-up"),
        TokenInfo("stock.high", L("Максимум дня"), "359.50"),
        TokenInfo("stock.low", L("Минимум дня"), "355.64"),
        TokenInfo("stock.prev", L("Цена закрытия вчера"), "355.58"),
        TokenInfo("stock.range", L("Где цена между минимумом и максимумом дня, %"), "75"),
        TokenInfo("stock.currency", L("Валюта"), "USD"),
        TokenInfo("stock.sign", L("Знак валюты"), "$"),
        TokenInfo("stock.open", L("1, пока биржа открыта"), "1"),
        TokenInfo("stock.price.history", L("Цена за торговый день (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["stock.price.history"] = (0..<72).map { i -> Double in
            let x = Double(i)
            let slow = 1.6 * sin(x / 7), fast = 0.9 * sin(x / 2.3)
            return 355.6 + slow + fast + x * 0.035
        }
        return ctx
    }

    func fetch(params: [String: String]) async -> DataContext? {
        let symbol = Self.symbol(params["symbol"])
        guard let data = await Net.get("https://query1.finance.yahoo.com/v8/finance/chart/\(Net.escape(symbol))?interval=5m&range=1d") else { return nil }
        return Self.parse(data, now: Date())
    }

    nonisolated static func symbol(_ text: String?) -> String {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return t.isEmpty ? "AAPL" : t
    }

    /// Reads `{"chart":{"result":[{"meta":{…},"timestamp":[…],"indicators":{"quote":[{"close":[…]}]}}]}}`.
    nonisolated static func parse(_ data: Data, now: Date) -> DataContext? {
        let json = JSONPath.parse(data)
        let meta = JSONPath.value(json, "chart.result.0.meta")
        guard let price = JSONPath.double(meta, "regularMarketPrice") else { return nil }
        var ctx = DataContext()
        func money(_ key: String, _ v: Double) {
            ctx.numbers[key] = v
            ctx.values[key] = Fmt.price(v)
        }
        ctx.set("stock.symbol", JSONPath.string(meta, "symbol") ?? "")
        ctx.set("stock.name", JSONPath.string(meta, "shortName") ?? JSONPath.string(meta, "longName") ?? JSONPath.string(meta, "symbol") ?? "")
        money("stock.price", price)
        ctx.set("stock.short", Fmt.compact(price))
        let previous = JSONPath.double(meta, "chartPreviousClose") ?? JSONPath.double(meta, "previousClose") ?? price
        let change = previous > 0 ? (price - previous) / previous * 100 : 0
        ctx.numbers["stock.change"] = change
        ctx.values["stock.change"] = String(format: "%.1f", change)
        ctx.set("stock.changeText", Fmt.percent(change))
        ctx.numbers["stock.changeAbs"] = price - previous
        ctx.values["stock.changeAbs"] = (price > previous ? "+" : "") + Fmt.price(price - previous)
        ctx.set("stock.color", Tint.change(change))
        ctx.set("stock.arrow", change >= 0 ? "↑" : "↓")
        ctx.set("stock.icon", change >= 0 ? "trend-up" : "trend-down")
        let high = JSONPath.double(meta, "regularMarketDayHigh") ?? price
        let low = JSONPath.double(meta, "regularMarketDayLow") ?? price
        money("stock.high", high)
        money("stock.low", low)
        money("stock.prev", previous)
        ctx.set("stock.range", high > low ? max(0, min(100, (price - low) / (high - low) * 100)) : 50)
        let currency = JSONPath.string(meta, "currency") ?? ""
        ctx.set("stock.currency", currency)
        ctx.set("stock.sign", CryptoSource.sign(currency))
        let start = JSONPath.double(meta, "currentTradingPeriod.regular.start") ?? 0
        let end = JSONPath.double(meta, "currentTradingPeriod.regular.end") ?? 0
        let t = now.timeIntervalSince1970
        ctx.set("stock.open", t >= start && t < end ? "1" : "0")
        let closes = ((JSONPath.value(json, "chart.result.0.indicators.quote.0.close") as? [Any]) ?? []).compactMap { JSONPath.number($0) }
        ctx.series["stock.price.history"] = Fmt.resample(closes, to: 72)
        return ctx
    }
}
