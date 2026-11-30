import Foundation

/// The latest headlines of a news feed (RSS 2.0 or Atom). Setting: `url`.
final class RSSSource: DataSource {
    let prefix = "rss"
    let title = L("Лента новостей")
    let interval: TimeInterval = 600
    let paramKeys = ["url"]

    let tokens: [TokenInfo] = [
        TokenInfo("rss.title", L("Самый свежий заголовок"), L("Учёные нашли воду на астероиде")),
        TokenInfo("rss.title2", L("Второй заголовок"), L("Сборная вышла в финал")),
        TokenInfo("rss.title3", L("Третий заголовок"), L("Открыта новая станция метро")),
        TokenInfo("rss.ticker", L("Пять заголовков одной строкой"), L("Учёные нашли воду на астероиде • Сборная вышла в финал • Открыта новая станция метро")),
        TokenInfo("rss.feed", L("Название ленты"), L("Новости")),
        TokenInfo("rss.count", L("Сколько записей в ленте"), "20"),
        TokenInfo("rss.age", L("Как давно вышла свежая запись"), L("12м")),
        TokenInfo("rss.ok", L("1, если лента прочитана"), "1"),
    ]

    func fetch(params: [String: String]) async -> DataContext? {
        let url = (params["url"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            var ctx = DataContext()
            for t in tokens { ctx.set(t.key, "") }
            ctx.set("rss.title", L("нет адреса ленты"))
            ctx.set("rss.ticker", L("нет адреса ленты"))
            ctx.set("rss.count", 0)
            ctx.set("rss.ok", "0")
            return ctx
        }
        guard let data = await Net.get(url, headers: ["Accept": "application/rss+xml, application/atom+xml, application/xml, text/xml, */*"]) else { return nil }
        return Self.parse(data, now: Date())
    }

    nonisolated struct Entry: Sendable, Equatable {
        var title: String
        var date: Date?
    }

    /// Reads a feed. Nil when there is not a single titled entry.
    nonisolated static func parse(_ data: Data, now: Date) -> DataContext? {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        let entries = reader.entries.filter { !$0.title.isEmpty }
        guard let first = entries.first else { return nil }
        var ctx = DataContext()
        ctx.set("rss.title", first.title)
        ctx.set("rss.title2", entries.count > 1 ? entries[1].title : "")
        ctx.set("rss.title3", entries.count > 2 ? entries[2].title : "")
        ctx.set("rss.ticker", entries.prefix(5).map(\.title).joined(separator: " • "))
        ctx.set("rss.feed", reader.feedTitle)
        ctx.set("rss.count", Double(entries.count))
        if let date = first.date {
            ctx.set("rss.age", Fmt.duration(minutes: Int(max(0, now.timeIntervalSince(date)) / 60)))
        } else {
            ctx.set("rss.age", "")
        }
        ctx.set("rss.ok", "1")
        return ctx
    }

    /// Text of a title: no tags, entities decoded, one line.
    nonisolated static func clean(_ raw: String) -> String {
        var s = raw
        if s.contains("<") { s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) }
        for (entity, char) in ["&amp;": "&", "&quot;": "\"", "&apos;": "'", "&#39;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&laquo;": "«", "&raquo;": "»", "&mdash;": "—", "&ndash;": "–"] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    /// "Mon, 30 Nov 2026 02:24:56 GMT", "Mon, 30 Nov 2026 05:24:56 +0300" or ISO 8601 ("2026-11-30T02:24:56Z").
    nonisolated static func date(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z"] {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: t) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: t)
    }
}

/// Collects feed entries: `<item>` of RSS and `<entry>` of Atom.
private nonisolated final class FeedReader: NSObject, XMLParserDelegate {
    var feedTitle = ""
    var entries: [RSSSource.Entry] = []

    private var path: [String] = []
    private var text = ""
    private var title = ""
    private var date = ""
    private var inEntry = false

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        let element = name.lowercased()
        path.append(element)
        text = ""
        if element == "item" || element == "entry" {
            inEntry = true
            title = ""
            date = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let element = name.lowercased()
        let parent = path.dropLast().last ?? ""
        if inEntry {
            switch element {
            case "title" where parent == "item" || parent == "entry": title = RSSSource.clean(text)
            case "pubdate", "published", "dc:date": date = text
            case "updated" where date.isEmpty: date = text
            case "item", "entry":
                entries.append(RSSSource.Entry(title: title, date: RSSSource.date(date)))
                inEntry = false
                // the newest twenty are plenty for a 72-pixel screen
                if entries.count >= 20 { parser.abortParsing() }
            default: break
            }
        } else if element == "title", feedTitle.isEmpty, parent == "channel" || parent == "feed" {
            feedTitle = RSSSource.clean(text)
        }
        if !path.isEmpty { path.removeLast() }
        text = ""
    }
}
