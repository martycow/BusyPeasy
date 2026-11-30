import AppKit
import Foundation

/// What a generated widget may use: the data keys that really exist, the icon names, and a few real widgets as examples.
nonisolated struct WidgetCatalog: Equatable, Sendable {
    struct Source: Equatable, Sendable {
        var prefix: String
        var title: String
        var tokens: [TokenInfo]
        /// Keys of histories, for `spark` layers.
        var series: [String]
        /// Widget settings the source reads (for example "city").
        var params: [String]
    }

    var sources: [Source]
    var icons: [String]
    var examples: [WidgetDefinition] = []

    /// Every key a template may read.
    var keys: Set<String> { Set(sources.flatMap { $0.tokens.map(\.key) + $0.series }) }
    var seriesKeys: Set<String> { Set(sources.flatMap(\.series)) }

    /// The live list: every registered data source with its tokens, and the icon library.
    @MainActor static func live() -> WidgetCatalog {
        let sources = DataHub.shared.sources.map { source -> Source in
            let sample = source.sample
            return Source(prefix: source.prefix, title: source.title, tokens: source.tokens,
                          series: sample.series.keys.sorted(), params: source.paramKeys)
        }
        // Two real widgets as examples: one with a bar, one with an icon and a chart when there are such.
        let builtin = WidgetLibrary.shared.widgets.filter(\.builtin)
        func uses(_ w: WidgetDefinition, _ kind: Layer.Kind) -> Bool { w.layouts.values.contains { $0.contains { $0.kind == kind } } }
        var examples: [WidgetDefinition] = []
        if let a = builtin.first(where: { uses($0, .bar) && uses($0, .icon) }) ?? builtin.first(where: { uses($0, .bar) }) { examples.append(a) }
        if let b = builtin.first(where: { !examples.contains($0) && uses($0, .text) && !uses($0, .spark) && $0.layouts.count == 3 }) { examples.append(b) }
        return WidgetCatalog(sources: sources, icons: IconLibrary.shared.names, examples: examples)
    }
}

/// Builds the request to the model from the real widget format and the real lists.
nonisolated enum WidgetPrompt {
    static let system = "You design widgets for BusyPeasy, a Mac app that draws on a BUSY Bar: a desk device with a 72×16 pixel RGB LED screen. You answer with one JSON object (a widget definition) and nothing else."

    static func build(description: String, catalog: WidgetCatalog) -> String {
        var s: [String] = []
        s.append("Make a widget for this request (it may be in Russian):")
        s.append("«\(description.trimmingCharacters(in: .whitespacesAndNewlines))»")
        s.append("")
        s.append(format)
        s.append("")
        s.append(fonts)
        s.append("")
        s.append(templates)
        s.append("")
        s.append("## Data keys — the ONLY keys that exist")
        s.append("A key that is not in this list shows as empty. Never invent keys. When the request needs a value that is not here, build the closest thing from these keys and say what is shown in \"summary\".")
        for source in catalog.sources {
            s.append("")
            var head = "### \(source.prefix) — \(source.title)"
            if !source.params.isEmpty {
                head += " (reads the widget settings: \(source.params.joined(separator: ", ")); add them to \"params\" when the widget needs them)"
            }
            s.append(head)
            for token in source.tokens where !source.series.contains(token.key) {
                s.append("- \(token.key) — \(token.title)" + (token.sample.isEmpty ? "" : " (for example: \(token.sample))"))
            }
            if !source.series.isEmpty {
                s.append("Histories, only for the \"series\" field of spark layers: \(source.series.joined(separator: ", "))")
            }
        }
        s.append("")
        s.append("## Icons — the ONLY pixel icon names that exist")
        s.append(catalog.icons.joined(separator: ", "))
        s.append("Each is about 8×8 pixels. An SF Symbol can be used as \"sf:<exact SF Symbol name>\" with \"h\" as its height in pixels, but only when no pixel icon fits; simple symbols only.")
        if !catalog.examples.isEmpty {
            s.append("")
            s.append("## Examples of real widgets")
            for example in catalog.examples { s.append(exampleJSON(example)) }
        }
        s.append("")
        s.append(rules)
        return s.joined(separator: "\n")
    }

    static func retry(problems: [WidgetProblem]) -> String {
        "The widget has problems:\n" + problems.map { "- " + $0.english }.joined(separator: "\n")
            + "\n\nFix all of them and send the whole corrected widget again as one JSON object. Use only data keys and icons from the lists above."
    }

    /// The widget format, from docs/ARCHITECTURE.md ("Widgets", "Layers"). Lists that exist in code are taken from the code.
    static var format: String {
        let sizes = WidgetSize.allCases.map { "\"\($0.rawValue)\" = \($0.width)×\(WidgetSize.height)" }.joined(separator: ", ")
        let kinds = Layer.Kind.allCases.map(\.rawValue).joined(separator: ", ")
        let params = WidgetParam.Kind.allCases.map(\.rawValue).joined(separator: ", ")
        let colors = RGBA.named.keys.filter { $0 != "grey" && $0 != "clear" }.sorted().joined(separator: ", ")
        // A prompt for the model, not interface text: it is never translated, but it names the language the widget must be in.
        let language = Loc.isRussian ? "Russian" : "English"
        let sample = Loc.isRussian ? (name: "Короткое имя", category: "Раздел", summary: "Одно предложение о том, что показывает виджет.", label: "Цвет")
                                   : (name: "Short name", category: "Section", summary: "One sentence about what the widget shows.", label: "Color")
        return """
        ## Widget format
        {
          "id": "user.short-latin-name", "name": "\(sample.name)", "category": "\(sample.category)", "summary": "\(sample.summary)",
          "symbol": "an SF Symbol name for the library list", "refresh": 1,
          "params": [{"key": "color", "label": "\(sample.label)", "kind": "color", "value": "#FFFFFF"}],
          "layouts": {
            "third": [ layers ],
            "half":  [ layers ],
            "full":  [ layers ]
          }
        }
        Sizes: \(sizes). Coordinates are pixels from the top-left corner of the widget; x grows right, y grows down, rows are 0…15.
        "refresh" is seconds between redraws: 1 for clocks and timers, 0.5 when something blinks, 5…60 for slow values.
        "params" are settings the user can change; kinds: \(params) ("choice" also has "options": ["a", "b"]). "value" is always a string. Read a setting in a template as {{param.key}}.
        "name", "category", "summary" and param labels are in \(language).

        ## Layers
        Layer kinds: \(kinds). Fields of every layer: "kind", "x", "y", and optionally "w", "h", "color", "visibleIf" (a condition), "blink" (true = on/off twice a second).
        A color is "#RRGGBB", one of the names (\(colors)), or a template that gives one.
        - text: "text" (a template), "font", "align" ("left", "center", "right"), "w", "scroll". Without "w", x is the left edge, the center or the right edge of the text, depending on "align". With "w", the text is aligned inside the box x…x+w-1 and clipped to it; "scroll": true scrolls text that does not fit. y is the top of the capital letters.
        - icon: "icon" (a name from the icon list, or a template that gives one), "color" (paints the icon's one-color pixels), "align"; for "sf:" names "h" is the height (default 8).
        - rect: "w", "h", "style": "fill" (default; "radius" rounds the corners), "stroke", "gradient" (left to right, "color" to "color2"), "gradient_v".
        - bar: "value" (a template that gives a number, as a string), "min" and "max" (numbers, default 0 and 100), "w", "h", "color", "color2" (the track), "style": "h" (default), "v", "dots", "segments" ("radius" = how many segments).
        - spark: "series" (a history key from the data list), "w", "h", "min"/"max" (default: automatic), "style": "line", "bars", "area".
        - spectrum: bars of the sound spectrum. "series" (default "audio.bands"), "w", "h", "radius" = width of one bar, "color" to "color2" across the bars. It moves only while the user listens to sound in the Music section.
        - image: do not use it.
        "x", "y", "w", "h", "radius" are whole numbers. "text", "value", "color", "icon", "visibleIf" are strings.
        """
    }

    /// Font sizes measured from the fonts the app really draws with.
    static var fonts: String {
        var lines = ["## Fonts", "Fixed-width pixel fonts with Latin and Cyrillic. Text width in pixels = number of characters × cell width."]
        for id in FontID.allCases {
            let font = Fonts.font(id)
            let fits = WidgetSize.allCases.map { "\($0.width / max(1, font.cellWidth)) in \($0.rawValue)" }.joined(separator: ", ")
            lines.append("- \(id.rawValue): cell \(font.cellWidth) px wide, capitals and digits \(font.capHeight) px high; characters that fit: \(fits)")
        }
        lines.append("Two rows of text fit in 16 px with tiny (y=1 and y=9) or small (y=0 and y=9). One row: huge at y=2 or y=3, large or bold at y=3, normal at y=4.")
        return lines.joined(separator: "\n")
    }

    /// From docs/ARCHITECTURE.md ("Templates").
    static let templates = """
    ## Templates
    {{key}} puts a value into text; {{key|filter}} and {{key|filter:arg|filter}} change it first.
    Filters: upper, lower, cap, pad:2 (zeros on the left), lpad:3 (spaces on the left), fixed:1 (decimals), int, abs, sign, pct (0…1 → 0…100), trunc:8 (first 8 characters), default:-- (when empty), ramp (a number 0…100 → a color from green to red), ramp:inv (red to green), add:1, sub:1, mul:2, div:2, mod:2 (arithmetic on a number).
    There is no arithmetic and no "if" inside templates: only the keys and the filters above.
    Conditions ("visibleIf"): a < b, <=, >, >=, ==, != between templates and literals, joined with && or ||. A side may be arithmetic with + - * / % and parentheses, for example {{time.ss}} % 2 == 0. A single value is true when it is not empty, 0, false, no or off. Example: "{{sys.cpu}} > 80".
    """

    static let rules = """
    ## Rules
    - Define all three layouts: "third", "half" and "full". Design each one for its own width; do not squeeze one layout into the others. "third" is only 24 pixels wide: one value, or an icon with a short value.
    - Everything must stay inside the canvas of its size. Check the width of every text with the font table, using the example values from the data list.
    - Use the screen: the main value big and readable, a small label or icon next to it, a bar or chart where it helps in the wider sizes.
    - Labels are in \(Loc.isRussian ? "Russian" : "English") and short. Put live values in templates; do not hard-code today's numbers.
    - No "alerts" unless the request asks for a sound or a light signal.
    - Answer with the JSON object only: no explanation, no code fence, no comments inside the JSON.
    """

    /// A widget as compact JSON without the internal layer ids.
    static func exampleJSON(_ widget: WidgetDefinition) -> String {
        guard let data = try? JSONEncoder().encode(widget), var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if var layouts = object["layouts"] as? [String: [[String: Any]]] {
            for (size, layers) in layouts {
                layouts[size] = layers.map { layer in
                    var l = layer
                    l["id"] = nil
                    return l
                }
            }
            object["layouts"] = layouts
        }
        object["alerts"] = nil
        guard let out = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: out, as: UTF8.self)
    }
}

/// One thing wrong with a generated widget.
nonisolated struct WidgetProblem: Equatable, Hashable, Sendable, Identifiable {
    /// For the user.
    var text: String
    /// For the model, when the problems are sent back to it.
    var english: String
    var id: String { english }
}

nonisolated struct WidgetParseError: Error, Equatable, Sendable {
    var problem: WidgetProblem
}

/// Reads a `WidgetDefinition` out of a model's answer, forgiving prose around the JSON and loose value types.
nonisolated enum WidgetAnswerParser {
    static func parse(_ text: String) throws -> WidgetDefinition {
        let cleaned = AnswerText.clean(text)
        var lastError: WidgetProblem?
        for candidate in AnswerText.jsonObjects(in: cleaned) {
            guard var object = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any] else { continue }
            // {"widget": {…}} wrappers
            if object["layouts"] == nil, let inner = object.values.compactMap({ $0 as? [String: Any] }).first(where: { $0["layouts"] != nil }) { object = inner }
            guard object["layouts"] != nil else { continue }
            let fixed = normalize(object)
            do {
                let data = try JSONSerialization.data(withJSONObject: fixed)
                return try JSONDecoder().decode(WidgetDefinition.self, from: data)
            } catch let error as DecodingError {
                lastError = describe(error)
            } catch {
                lastError = WidgetProblem(text: L("Ответ не читается как виджет."), english: "The JSON could not be read as a widget: \(error.localizedDescription)")
            }
        }
        throw WidgetParseError(problem: lastError ?? WidgetProblem(
            text: L("В ответе модели нет описания виджета."),
            english: "No widget found in the answer. Send one valid JSON object with \"name\" and \"layouts\" (third, half, full). No comments or trailing commas."))
    }

    /// Repairs the value types models get wrong: numbers where the app wants strings and the other way round.
    static func normalize(_ input: [String: Any]) -> [String: Any] {
        var object = input.filter { !($0.value is NSNull) }
        func string(_ v: Any) -> Any {
            if let s = v as? String { return s }
            if let n = v as? NSNumber {
                if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "1" : "0" }
                let d = n.doubleValue
                return d == d.rounded() ? String(Int(d)) : String(d)
            }
            return v
        }
        func int(_ v: Any) -> Any {
            if let n = v as? NSNumber { return Int(n.doubleValue.rounded()) }
            if let s = v as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)) { return Int(d.rounded()) }
            return v
        }
        func double(_ v: Any) -> Any {
            if let s = v as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)) { return d }
            return v
        }
        func bool(_ v: Any) -> Any {
            if let s = v as? String { return ["true", "1", "yes"].contains(s.lowercased()) }
            return v
        }
        if object["id"] as? String == nil { object["id"] = "user.widget" }
        for key in ["name", "category", "summary", "symbol"] { if let v = object[key] { object[key] = string(v) } }
        if let v = object["refresh"] { object["refresh"] = double(v) }
        if let params = object["params"] as? [[String: Any]] {
            object["params"] = params.map { param -> [String: Any] in
                var p = param.filter { !($0.value is NSNull) }
                for key in ["key", "label", "value"] { if let v = p[key] { p[key] = string(v) } }
                if let options = p["options"] as? [Any] { p["options"] = options.map(string) }
                return p
            }
        }
        if let layouts = object["layouts"] as? [String: Any] {
            var out: [String: Any] = [:]
            for (size, value) in layouts {
                guard let layers = value as? [[String: Any]] else { continue }
                out[size.lowercased()] = layers.map { layer -> [String: Any] in
                    var l = layer.filter { !($0.value is NSNull) }
                    for key in ["text", "color", "color2", "icon", "value", "series", "style", "visibleIf"] { if let v = l[key] { l[key] = string(v) } }
                    for key in ["x", "y", "w", "h", "radius"] { if let v = l[key] { l[key] = int(v) } }
                    for key in ["min", "max"] { if let v = l[key] { l[key] = double(v) } }
                    for key in ["scroll", "blink"] { if let v = l[key] { l[key] = bool(v) } }
                    for key in ["kind", "font", "align"] { if let v = l[key] as? String { l[key] = v.lowercased() } }
                    l["id"] = nil
                    return l
                }
            }
            object["layouts"] = out
        }
        if let alerts = object["alerts"] as? [[String: Any]] {
            object["alerts"] = alerts.map { alert -> [String: Any] in
                var a = alert.filter { !($0.value is NSNull) }
                if let v = a["when"] { a["when"] = string(v) }
                if let v = a["cooldown"] { a["cooldown"] = double(v) }
                return a
            }
        }
        return object
    }

    private static func describe(_ error: DecodingError) -> WidgetProblem {
        func path(_ keys: [CodingKey]) -> String {
            keys.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".").replacingOccurrences(of: ".[", with: "[")
        }
        switch error {
        case .keyNotFound(let key, let context):
            let where_ = path(context.codingPath + [key])
            return WidgetProblem(text: String(localized: "В ответе нет обязательного поля \(where_)."), english: "Required field \"\(where_)\" is missing.")
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            let where_ = path(context.codingPath)
            return WidgetProblem(text: String(localized: "Поле \(where_) записано не так, как нужно."), english: "Field \"\(where_)\" has the wrong type: \(context.debugDescription)")
        case .dataCorrupted(let context):
            let where_ = path(context.codingPath)
            let last = context.codingPath.last?.stringValue ?? ""
            var allowed = ""
            if last == "kind", context.codingPath.count > 1, context.codingPath.contains(where: { $0.stringValue == "layouts" }) {
                allowed = " Allowed layer kinds: \(Layer.Kind.allCases.map(\.rawValue).joined(separator: ", "))."
            } else if last == "kind" {
                allowed = " Allowed param kinds: \(WidgetParam.Kind.allCases.map(\.rawValue).joined(separator: ", "))."
            } else if last == "font" {
                allowed = " Allowed fonts: \(FontID.allCases.map(\.rawValue).joined(separator: ", "))."
            } else if last == "align" {
                allowed = " Allowed: left, center, right."
            }
            return WidgetProblem(text: String(localized: "В поле \(where_) значение, которого приложение не знает."), english: "Field \"\(where_)\" has a value the app does not know.\(allowed)")
        @unknown default:
            return WidgetProblem(text: L("Ответ не читается как виджет."), english: "The JSON could not be read as a widget.")
        }
    }
}

/// Checks a widget against what the app really has and really draws.
enum WidgetValidator {
    static func problems(_ widget: WidgetDefinition, catalog: WidgetCatalog, context: DataContext) -> [WidgetProblem] {
        var out: [WidgetProblem] = []
        func add(_ text: String, _ english: String) {
            let p = WidgetProblem(text: text, english: english)
            if !out.contains(p) { out.append(p) }
        }

        // All three sizes.
        for size in WidgetSize.allCases where (widget.layouts[size.rawValue] ?? []).isEmpty {
            add(String(localized: "Нет раскладки для размера \(size.title) (\(size.width)×\(WidgetSize.height))."),
                "The layout \"\(size.rawValue)\" (\(size.width)×\(WidgetSize.height)) is missing or empty. All three layouts are required.")
        }
        for key in widget.layouts.keys.sorted() where WidgetSize(rawValue: key) == nil {
            add(String(localized: "Лишняя раскладка «\(key)»: таких размеров нет."), "Unknown layout name \"\(key)\". Only \"third\", \"half\" and \"full\" exist.")
        }

        // Only keys that exist.
        let known = catalog.keys
        for key in widget.dataKeys.sorted() where !known.contains(key) {
            let prefix = key.split(separator: ".").first.map(String.init) ?? key
            let source = catalog.sources.first { $0.prefix == prefix }
            let hint = source.map { "Keys of \"\(prefix)\": " + $0.tokens.map(\.key).prefix(40).joined(separator: ", ") + "." }
                ?? "Sources that exist: " + catalog.sources.map(\.prefix).joined(separator: ", ") + "."
            add(String(localized: "Значения «\(key)» не существует."), "The data key \"\(key)\" does not exist. \(hint)")
        }
        let declared = Set(widget.params.map(\.key))
        let sourceParams = Set(catalog.sources.flatMap(\.params))
        let alertTemplates = (widget.alerts ?? []).map(\.when)

        for size in WidgetSize.allCases {
            let layers = widget.layouts[size.rawValue] ?? []
            let params = widget.defaultParams
            for (n, layer) in layers.enumerated() {
                let name = "\(size.rawValue)[\(n)] (\(layer.kind.rawValue))"
                // settings used but not declared
                for template in layer.templates {
                    for param in paramKeys(in: template) where !declared.contains(param) {
                        add(String(localized: "Настройка «\(param)» используется, но не объявлена."),
                            "{{param.\(param)}} is used in \(name) but \"params\" has no entry with \"key\": \"\(param)\".")
                    }
                }
                switch layer.kind {
                case .spark:
                    let series = layer.series ?? ""
                    if !catalog.seriesKeys.contains(series) {
                        add(String(localized: "Графику нужна история, а «\(series)» ею не является."),
                            "\(name): \"series\" must be a history key. Histories that exist: \(catalog.seriesKeys.sorted().joined(separator: ", ")).")
                    }
                case .spectrum:
                    let series = layer.series ?? "audio.bands"
                    if !catalog.seriesKeys.contains(series) {
                        add(String(localized: "Спектру нужна история, а «\(series)» ею не является."),
                            "\(name): \"series\" must be a history key, normally \"audio.bands\".")
                    }
                case .image:
                    add(String(localized: "Слой «\(layer.kind.title)» в виджете от ИИ не поддерживается."), "\(name): do not use \"\(layer.kind.rawValue)\" layers.")
                case .icon:
                    let icon = (layer.icon ?? "").trimmingCharacters(in: .whitespaces)
                    if icon.isEmpty {
                        add(L("У значка не указано имя."), "\(name): \"icon\" is empty.")
                    } else if !icon.contains("{{") {
                        if icon.hasPrefix("sf:") {
                            if NSImage(systemSymbolName: String(icon.dropFirst(3)), accessibilityDescription: nil) == nil {
                                add(String(localized: "Значка «\(icon)» нет в системе."), "\(name): the SF Symbol \"\(icon.dropFirst(3))\" does not exist. Use a pixel icon from the list instead.")
                            }
                        } else if !icon.hasPrefix("asset:"), !catalog.icons.contains(icon) {
                            add(String(localized: "Значка «\(icon)» нет."), "\(name): the icon \"\(icon)\" does not exist. Icons that exist: \(catalog.icons.joined(separator: ", ")).")
                        }
                    }
                case .text:
                    if (layer.text ?? "").isEmpty { add(L("У текстового слоя нет текста."), "\(name): \"text\" is empty.") }
                case .bar:
                    if (layer.value ?? "").isEmpty { add(L("У шкалы не указано значение."), "\(name): \"value\" is empty; give a template that produces a number.") }
                case .rect: break
                }
                if let overflow = overflow(layer, size: size, context: context, params: params) {
                    add(String(localized: "Размер \(size.title): \(overflow.text)"), "\(name): \(overflow.english)")
                }
            }
            // Something must be drawn.
            if !layers.isEmpty {
                let drawn = WidgetRenderer.render(widget, size: size, ctx: context, time: 0.2)
                if drawn.isBlank {
                    add(String(localized: "В размере \(size.title) ничего не рисуется."),
                        "The layout \"\(size.rawValue)\" draws nothing with the example values: check keys, colors, coordinates and \"visibleIf\".")
                }
            }
        }
        for template in alertTemplates {
            for param in paramKeys(in: template) where !declared.contains(param) && !sourceParams.contains(param) {
                add(String(localized: "Настройка «\(param)» используется, но не объявлена."), "{{param.\(param)}} is used in an alert but is not declared in \"params\".")
            }
        }
        return out
    }

    /// Names of `{{param.x}}` settings in a template.
    nonisolated static func paramKeys(in template: String) -> [String] {
        var out: [String] = []
        var rest = Substring(template)
        while let open = rest.range(of: "{{") {
            guard let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) else { break }
            let key = rest[open.upperBound..<close.lowerBound].split(separator: "|").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if key.hasPrefix("param.") { out.append(String(key.dropFirst(6))) }
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// Says when a layer sticks out of its canvas (measured with the example values).
    private static func overflow(_ layer: Layer, size: WidgetSize, context: DataContext, params: [String: String]) -> (text: String, english: String)? {
        let width = size.width, height = WidgetSize.height
        switch layer.kind {
        case .text:
            let text = Template.render(layer.text ?? "", context, params: params)
            let font = Fonts.font(layer.font ?? .small)
            let fontName = (layer.font ?? .small).rawValue
            if layer.y < -1 || layer.y + font.capHeight > height {
                return (String(localized: "текст «\(text)» не помещается по высоте."),
                        "the text at y=\(layer.y) with font \(fontName) (\(font.capHeight) px high) goes outside rows 0…15.")
            }
            if let w = layer.w, w > 0 {
                // One pixel over is allowed: the last column of a fixed-width letter is empty, so a box of five 5-pixel letters is 25 wide.
                if layer.x < 0 || layer.x + w > width + 1 {
                    return (L("поле текста выходит за край."), "the text box x=\(layer.x), w=\(w) goes outside the \(width)-pixel canvas.")
                }
                let tw = font.width(of: text)
                if tw > w, layer.scroll != true {
                    return (String(localized: "текст «\(text)» шире своего поля и обрежется."),
                            "the text \"\(text)\" is \(tw) px wide with font \(fontName) but its box is \(w) px: use a smaller font, a shorter text, or \"scroll\": true.")
                }
                return nil
            }
            guard !text.isEmpty else { return nil }
            let tw = font.width(of: text)
            var left = layer.x
            switch layer.align ?? .left {
            case .left: break
            case .center: left -= tw / 2
            case .right: left -= tw
            }
            if left < 0 || left + tw > width {
                return (String(localized: "текст «\(text)» не помещается по ширине."),
                        "the text \"\(text)\" is \(tw) px wide with font \(fontName) and spans x=\(left)…\(left + tw - 1), outside the \(width)-pixel canvas: use a smaller font, a shorter text, or a box with \"w\" and \"scroll\": true.")
            }
        case .rect, .bar, .spark:
            let w = layer.w ?? width, h = layer.h ?? (layer.kind == .bar ? 2 : (layer.kind == .spark ? 8 : height))
            if layer.x < 0 || layer.y < 0 || layer.x + w > width || layer.y + h > height {
                return (String(localized: "слой «\(layer.kind.title)» выходит за край."),
                        "x=\(layer.x), y=\(layer.y), w=\(w), h=\(h) goes outside the \(width)×\(height) canvas.")
            }
        case .icon:
            if layer.x < -1 || layer.y < -1 || layer.x >= width || layer.y >= height {
                return (L("значок стоит за краем."), "the icon at x=\(layer.x), y=\(layer.y) is outside the \(width)×\(height) canvas.")
            }
        case .image, .spectrum: break
        }
        return nil
    }
}

/// A generated widget with what is still wrong with it (ideally nothing).
nonisolated struct WidgetGeneration: Equatable, Sendable {
    var widget: WidgetDefinition
    var problems: [WidgetProblem]
    /// 1, or 2 when the problems were sent back to the model.
    var attempts: Int
    /// The model's last answer, for the curious.
    var answer: String
}

enum WidgetGenerator {
    /// Asks the model for a widget, checks it, and sends the problems back once when there are any.
    static func generate(description: String, provider: any AIProvider, model: String, catalog: WidgetCatalog, context: DataContext,
                         progress: (String) -> Void = { _ in }) async throws -> WidgetGeneration {
        let prompt = WidgetPrompt.build(description: description, catalog: catalog)
        var messages = [AIMessage.user(prompt)]
        progress(L("Модель придумывает виджет…"))
        var answer = try await provider.text(AITextRequest(model: model, system: WidgetPrompt.system, messages: messages))
        var (widget, problems) = check(answer, catalog: catalog, context: context)
        var attempts = 1
        if !problems.isEmpty {
            progress(String(localized: "Есть замечания (\(problems.count)) — модель исправляет…"))
            messages += [.assistant(answer), .user(WidgetPrompt.retry(problems: problems))]
            let second = try await provider.text(AITextRequest(model: model, system: WidgetPrompt.system, messages: messages))
            let (widget2, problems2) = check(second, catalog: catalog, context: context)
            attempts = 2
            // Keep the better of the two: a readable widget beats an unreadable one, fewer problems beat more.
            if widget2 != nil, widget == nil || problems2.count <= problems.count {
                widget = widget2; problems = problems2; answer = second
            }
        }
        guard var result = widget else {
            throw AIError(kind: .badAnswer, message: L("Модель не смогла описать виджет в нужном виде."),
                          hint: L("Попробуйте ещё раз, опишите проще или выберите модель сильнее."),
                          detail: problems.map(\.text).joined(separator: " "))
        }
        if result.name.isEmpty || result.name == result.id { result.name = String(description.prefix(24)) }
        if result.category.isEmpty || result.category == L("Разное") { result.category = L("ИИ") }
        return WidgetGeneration(widget: result, problems: problems, attempts: attempts, answer: answer)
    }

    private static func check(_ answer: String, catalog: WidgetCatalog, context: DataContext) -> (WidgetDefinition?, [WidgetProblem]) {
        do {
            let widget = try WidgetAnswerParser.parse(answer)
            return (widget, WidgetValidator.problems(widget, catalog: catalog, context: context))
        } catch let error as WidgetParseError {
            return (nil, [error.problem])
        } catch {
            return (nil, [WidgetProblem(text: L("Ответ не читается."), english: "The answer could not be read.")])
        }
    }
}

/// Makes pictures with a provider: by the image endpoint, or pixel by pixel through a text model.
enum PictureGenerator {
    /// "Pixel by pixel": the model writes a palette and rows; an unusable answer is sent back once with what is wrong.
    static func pixels(prompt: String, target: PixelTarget, colors: Int, allowText: Bool, provider: any AIProvider, model: String,
                       progress: (String) -> Void = { _ in }) async throws -> PixelAnswer {
        var messages = [AIMessage.user(PixelPrompt.pixels(prompt, target: target, colors: colors, allowText: allowText))]
        progress(L("Модель рисует по точкам…"))
        let first = try await provider.text(AITextRequest(model: model, system: PixelPrompt.system, messages: messages))
        do {
            return try PixelAnswerParser.parse(first, target: target)
        } catch let error as PixelParseError {
            progress(L("Рисунок не получился — модель пробует ещё раз…"))
            messages += [.assistant(String(first.prefix(6000))), .user(PixelPrompt.retry(problems: error.problems, target: target))]
            let second = try await provider.text(AITextRequest(model: model, system: PixelPrompt.system, messages: messages))
            do {
                var answer = try PixelAnswerParser.parse(second, target: target)
                answer.notes.insert(L("Получилось со второй попытки."), at: 0)
                return answer
            } catch is PixelParseError {
                throw AIError(kind: .badAnswer, message: L("Модель дважды прислала рисунок, который не удалось разобрать."),
                              hint: L("Попробуйте ещё раз, возьмите размер поменьше или модель сильнее. Широкие картинки 72×16 по точкам удаются не всем моделям."))
            }
        }
    }

    /// "Image model": asks for a big picture. Returns the picture's bytes; turning it into LED pixels is `ImageConversion`.
    /// When the wide size is refused, asks again with a standard one.
    static func image(prompt: String, target: PixelTarget, colors: Int, allowText: Bool, provider: any AIProvider, model: String, quality: String = "low",
                      progress: (String) -> Void = { _ in }) async throws -> Data {
        let plan = ImagePlan.plan(for: target, model: model)
        progress(L("Модель рисует картинку…"))
        func ask(_ plan: ImagePlan) async throws -> Data {
            let text = PixelPrompt.image(prompt, target: target, plan: plan, colors: colors, allowText: allowText)
            return try await provider.image(AIImageRequest(model: model, prompt: text, size: plan.size, quality: quality))
        }
        do {
            return try await ask(plan)
        } catch let error as AIError where error.kind == .badRequest && plan.size != plan.fallback && Self.isAboutSize(error.detail) {
            progress(L("Этот размер модель не умеет — пробуем обычный…"))
            return try await ask(plan.usingFallback(for: target))
        }
    }

    nonisolated static func isAboutSize(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["size", "resolution", "dimension", "aspect", "width", "height"].contains { t.contains($0) }
    }
}
