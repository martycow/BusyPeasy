import Foundation

/// Price of a coin from CoinGecko's public API (free, no key, about 10 requests a minute per address).
/// Settings: `coin` (CoinGecko id like "bitcoin", or a common ticker like "BTC"), `currency` ("usd", "eur", "rub"…).
final class CryptoSource: DataSource {
    let prefix = "crypto"
    let title = L("Криптовалюта")
    let interval: TimeInterval = 180
    let paramKeys = ["coin", "currency"]

    let tokens: [TokenInfo] = [
        TokenInfo("crypto.price", L("Цена монеты"), "59993"),
        TokenInfo("crypto.short", L("Цена коротко, до 5 знаков"), "60.0K"),
        TokenInfo("crypto.change", L("Изменение за 24 часа, %"), "1.2"),
        TokenInfo("crypto.changeText", L("Изменение со знаком и %"), "+1.2%"),
        TokenInfo("crypto.color", L("Зелёный при росте, красный при падении"), Tint.up),
        TokenInfo("crypto.arrow", L("Стрелка вверх или вниз"), "↑"),
        TokenInfo("crypto.icon", L("Значок тренда"), "trend-up"),
        TokenInfo("crypto.coinIcon", L("Значок монеты"), "btc"),
        TokenInfo("crypto.symbol", L("Тикер монеты"), "BTC"),
        TokenInfo("crypto.name", L("Название монеты"), "Bitcoin"),
        TokenInfo("crypto.high", L("Максимум за 24 часа"), "60870"),
        TokenInfo("crypto.low", L("Минимум за 24 часа"), "58319"),
        TokenInfo("crypto.range", L("Где цена между минимумом и максимумом дня, %"), "66"),
        TokenInfo("crypto.currency", L("Валюта цены"), "USD"),
        TokenInfo("crypto.sign", L("Знак валюты"), "$"),
        TokenInfo("crypto.rank", L("Место по капитализации"), "1"),
        TokenInfo("crypto.price.history", L("Цена по часам за последние 3 дня (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["crypto.price.history"] = (0..<72).map { i -> Double in
            let x = Double(i)
            let slow = 900 * sin(x / 9), fast = 500 * sin(x / 3.1)
            return 58800 + slow + fast + x * 9
        }
        return ctx
    }

    func fetch(params: [String: String]) async -> DataContext? {
        let coin = Self.coinID(params["coin"])
        let currency = Self.clean(params["currency"], fallback: "usd")
        let url = "https://api.coingecko.com/api/v3/coins/markets?vs_currency=\(Net.escape(currency))&ids=\(Net.escape(coin))&sparkline=true&price_change_percentage=24h"
        guard let data = await Net.get(url) else { return nil }
        return Self.parse(data, currency: currency)
    }

    nonisolated static func clean(_ text: String?, fallback: String) -> String {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.isEmpty ? fallback : t
    }

    private nonisolated static let tickers: [String: String] = [
        "btc": "bitcoin", "eth": "ethereum", "sol": "solana", "ton": "the-open-network", "doge": "dogecoin", "xrp": "ripple",
        "bnb": "binancecoin", "ada": "cardano", "ltc": "litecoin", "usdt": "tether", "usdc": "usd-coin", "trx": "tron",
        "dot": "polkadot", "avax": "avalanche-2", "link": "chainlink", "xmr": "monero", "not": "notcoin", "shib": "shiba-inu",
        "matic": "matic-network", "pol": "polygon-ecosystem-token", "atom": "cosmos", "near": "near", "pepe": "pepe",
    ]

    /// "BTC" → "bitcoin"; anything else is taken as a CoinGecko id ("Bitcoin Cash" → "bitcoin-cash").
    nonisolated static func coinID(_ text: String?) -> String {
        let t = clean(text, fallback: "bitcoin")
        return tickers[t] ?? t.replacingOccurrences(of: " ", with: "-")
    }

    /// "$", "€", "£", "¥"; the ruble is "р" because the pixel fonts have no "₽".
    nonisolated static func sign(_ currency: String) -> String {
        switch currency.lowercased() {
        case "usd": "$"
        case "eur": "€"
        case "gbp": "£"
        case "jpy", "cny": "¥"
        case "rub": L("р")
        default: ""
        }
    }

    /// Reads CoinGecko `/coins/markets`: a list with one object per coin.
    nonisolated static func parse(_ data: Data, currency: String) -> DataContext? {
        let json = JSONPath.parse(data)
        guard let price = JSONPath.double(json, "0.current_price") else { return nil }
        var ctx = DataContext()
        func money(_ key: String, _ v: Double) {
            ctx.numbers[key] = v
            ctx.values[key] = Fmt.price(v)
        }
        money("crypto.price", price)
        ctx.set("crypto.short", Fmt.compact(price))
        let change = JSONPath.double(json, "0.price_change_percentage_24h") ?? 0
        ctx.numbers["crypto.change"] = change
        ctx.values["crypto.change"] = String(format: "%.1f", change)
        ctx.set("crypto.changeText", Fmt.percent(change))
        ctx.set("crypto.color", Tint.change(change))
        ctx.set("crypto.arrow", change >= 0 ? "↑" : "↓")
        ctx.set("crypto.icon", change >= 0 ? "trend-up" : "trend-down")
        let symbol = (JSONPath.string(json, "0.symbol") ?? "").uppercased()
        ctx.set("crypto.symbol", symbol)
        ctx.set("crypto.coinIcon", ["BTC": "btc", "ETH": "eth"][symbol] ?? "coin")
        ctx.set("crypto.name", JSONPath.string(json, "0.name") ?? symbol)
        let high = JSONPath.double(json, "0.high_24h") ?? price
        let low = JSONPath.double(json, "0.low_24h") ?? price
        money("crypto.high", high)
        money("crypto.low", low)
        ctx.set("crypto.range", high > low ? max(0, min(100, (price - low) / (high - low) * 100)) : 50)
        ctx.set("crypto.currency", currency.uppercased())
        ctx.set("crypto.sign", sign(currency))
        ctx.set("crypto.rank", JSONPath.double(json, "0.market_cap_rank") ?? 0)
        let spark = ((JSONPath.value(json, "0.sparkline_in_7d.price") as? [Any]) ?? []).compactMap { JSONPath.number($0) }
        ctx.series["crypto.price.history"] = Array(spark.suffix(71)) + [price]
        return ctx
    }
}
