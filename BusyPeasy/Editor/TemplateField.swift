import SwiftUI

/// What the user is typing inside `{{ }}` at the cursor: the start of a value's name, or of a filter after `|`.
nonisolated struct TemplateCompletion: Equatable {
    enum Kind: Equatable { case key, filter }

    var kind: Kind
    /// What is typed so far: "sys.c" in "{{sys.c", "ra" in "{{sys.cpu|ra".
    var partial: String
    /// The part of the text that the chosen suggestion replaces.
    var range: Range<String.Index>

    /// Nil when the cursor is not inside an open `{{`.
    static func at(_ text: String, cursor: String.Index) -> TemplateCompletion? {
        guard cursor >= text.startIndex, cursor <= text.endIndex else { return nil }
        let head = text[..<cursor]
        guard let open = head.range(of: "{{", options: .backwards) else { return nil }
        let inside = head[open.upperBound...]
        // already closed before the cursor, or a line break in between: not typing a value
        if inside.contains("}}") || inside.contains("\n") { return nil }
        if let bar = inside.lastIndex(of: "|") {
            let start = inside.index(after: bar)
            return TemplateCompletion(kind: .filter, partial: String(inside[start...]).trimmingCharacters(in: .whitespaces), range: start..<cursor)
        }
        return TemplateCompletion(kind: .key, partial: String(inside).trimmingCharacters(in: .whitespaces), range: open.upperBound..<cursor)
    }

    /// The text with the suggestion in place, and where the cursor goes.
    /// A whole value closes its braces; a source prefix ("time.") and a filter with an argument leave them open.
    func apply(_ suggestion: TemplateSuggestion, to text: String) -> (text: String, cursor: String.Index) {
        var out = text
        let offset = text.distance(from: text.startIndex, to: range.lowerBound)
        out.replaceSubrange(range, with: suggestion.insert)
        var cursor = out.index(out.startIndex, offsetBy: offset + suggestion.insert.count)
        if suggestion.closes {
            if out[cursor...].hasPrefix("}}") {
                cursor = out.index(cursor, offsetBy: 2)
            } else {
                out.insert(contentsOf: "}}", at: cursor)
                cursor = out.index(cursor, offsetBy: 2)
            }
        }
        return (out, cursor)
    }
}

/// One line of the suggestion list.
nonisolated struct TemplateSuggestion: Identifiable, Equatable, Sendable {
    /// What is put into the text: "sys.cpu", "time.", "pad:2".
    var insert: String
    /// What it means, in the user's language.
    var title: String
    /// Example of the value, or the name of the source.
    var detail: String = ""
    /// False for a source prefix: the list stays open for the rest of the name.
    var closes = true

    var id: String { insert }
}

nonisolated enum TemplateSuggestions {
    /// The filters a value can go through, with what each one does.
    static var filters: [TemplateSuggestion] {
        [
            TemplateSuggestion(insert: "upper", title: L("ЗАГЛАВНЫМИ БУКВАМИ")),
            TemplateSuggestion(insert: "lower", title: L("строчными буквами")),
            TemplateSuggestion(insert: "cap", title: L("С заглавной буквы")),
            TemplateSuggestion(insert: "int", title: L("Округлить до целого"), detail: "3.7 → 4"),
            TemplateSuggestion(insert: "fixed:1", title: L("Знаков после запятой: число после двоеточия"), detail: "3.14159 → 3.1"),
            TemplateSuggestion(insert: "pad:2", title: L("Дополнить нулями слева до длины"), detail: "7 → 07"),
            TemplateSuggestion(insert: "lpad:3", title: L("Дополнить пробелами слева до длины"), detail: "7 → \"  7\""),
            TemplateSuggestion(insert: "trunc:8", title: L("Обрезать до стольких букв"), detail: ""),
            TemplateSuggestion(insert: "default:--", title: L("Что показать, когда значения нет"), detail: "→ --"),
            TemplateSuggestion(insert: "add:1", title: L("Прибавить число"), detail: "5 → 6"),
            TemplateSuggestion(insert: "sub:1", title: L("Вычесть число"), detail: "5 → 4"),
            TemplateSuggestion(insert: "mul:2", title: L("Умножить на число"), detail: "5 → 10"),
            TemplateSuggestion(insert: "div:2", title: L("Разделить на число"), detail: "5 → 2.50"),
            TemplateSuggestion(insert: "mod:2", title: L("Остаток от деления"), detail: "5 → 1"),
            TemplateSuggestion(insert: "sign", title: L("Плюс перед положительным числом"), detail: "5 → +5"),
            TemplateSuggestion(insert: "abs", title: L("Без знака"), detail: "-5 → 5"),
            TemplateSuggestion(insert: "pct", title: L("Доля 0…1 как проценты"), detail: "0.42 → 42"),
            TemplateSuggestion(insert: "ramp", title: L("Число 0…100 как цвет: зелёный → красный"), detail: "#34C759"),
            TemplateSuggestion(insert: "ramp:inv", title: L("Число 0…100 как цвет: красный → зелёный"), detail: "#FF3B30"),
        ]
    }

    /// Picks and orders what fits the typed start. `values` are (key, title, sample, source title); `sources` are (prefix, title).
    static func matches(_ completion: TemplateCompletion, values: [(key: String, title: String, sample: String, source: String)],
                        sources: [(prefix: String, title: String)], limit: Int = 60) -> [TemplateSuggestion] {
        let typed = completion.partial.lowercased()
        if completion.kind == .filter {
            return filters.filter { typed.isEmpty || $0.insert.hasPrefix(typed) || $0.title.lowercased().contains(typed) }
        }
        var out: [TemplateSuggestion] = []
        // nothing typed, or no dot yet: offer the sources first, so the list is short enough to read
        if !typed.contains(".") {
            for s in sources where typed.isEmpty || s.prefix.hasPrefix(typed) || s.title.lowercased().contains(typed) {
                out.append(TemplateSuggestion(insert: s.prefix + ".", title: s.title, detail: "…", closes: false))
            }
        }
        guard !typed.isEmpty else { return out }
        // then the values: names that start with what is typed, then names and descriptions that contain it
        var starts: [TemplateSuggestion] = [], contains: [TemplateSuggestion] = []
        for v in values {
            let key = v.key.lowercased()
            let item = TemplateSuggestion(insert: v.key, title: v.title, detail: v.sample.isEmpty ? v.source : v.sample)
            if key.hasPrefix(typed) {
                starts.append(item)
            } else if key.contains(typed) || v.title.lowercased().contains(typed) {
                contains.append(item)
            }
        }
        out += starts.sorted { $0.insert < $1.insert } + contains.sorted { $0.insert < $1.insert }
        return Array(out.prefix(limit))
    }

    /// Names inside `{{ }}` that no source and no setting gives. Unfinished names (the cursor is still in them) are skipped by the caller.
    static func unknown(in text: String, known: Set<String>, params: Set<String>) -> [String] {
        var out: [String] = []
        var rest = Substring(text)
        while let open = rest.range(of: "{{"), let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) {
            let name = rest[open.upperBound..<close.lowerBound].split(separator: "|").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if name.hasPrefix("param.") {
                if !params.contains(String(name.dropFirst(6))) { out.append(name) }
            } else if !name.isEmpty, !known.contains(name) {
                out.append(name)
            }
            rest = rest[close.upperBound...]
        }
        return out
    }
}

/// A text field for texts with live values. While the cursor is inside `{{`, a list under the field shows the
/// values that exist (and after `|`, the filters), narrowed by what is typed. ↑ ↓ choose, Return or Tab inserts, Esc hides.
struct TemplateField: View {
    enum Mode {
        /// Text with `{{values}}`.
        case template
        /// The bare name of a history, for charts: suggestions as soon as something is typed.
        case series
    }

    let prompt: String
    @Binding var text: String
    let widget: WidgetDefinition
    var mode: Mode = .template
    var multiline = false
    var monospaced = true

    @State private var selection: TextSelection?
    @State private var highlighted = 0
    @State private var dismissed = false
    @FocusState private var focused: Bool

    init(_ prompt: String, text: Binding<String>, widget: WidgetDefinition, mode: Mode = .template, multiline: Bool = false, monospaced: Bool = true) {
        self.prompt = prompt
        self._text = text
        self.widget = widget
        self.mode = mode
        self.multiline = multiline
        self.monospaced = monospaced
    }

    private var cursor: String.Index {
        if let selection, case .selection(let range) = selection.indices, range.lowerBound <= text.endIndex { return range.lowerBound }
        return text.endIndex
    }

    /// For pictures of the interface: the list is open without the field having the keyboard.
    static let alwaysOpen = ProcessInfo.processInfo.environment["BUSYPEASY_SHOW_COMPLETION"] != nil

    private var completion: TemplateCompletion? {
        guard focused || Self.alwaysOpen, !dismissed else { return nil }
        if mode == .series {
            return text.isEmpty ? nil : TemplateCompletion(kind: .key, partial: text, range: text.startIndex..<text.endIndex)
        }
        return TemplateCompletion.at(text, cursor: cursor)
    }

    private func suggestions(_ completion: TemplateCompletion) -> [TemplateSuggestion] {
        let hub = DataHub.shared
        if mode == .series {
            let typed = completion.partial.lowercased()
            let all = hub.sources.flatMap { source in source.tokens.filter { Self.isSeries($0.key) }.map { (token: $0, source: source.title) } }
            let found = all.filter { $0.token.key.lowercased().contains(typed) || $0.token.title.lowercased().contains(typed) }
            // the name is already complete and the only match: nothing to suggest
            if found.count == 1, found[0].token.key == text { return [] }
            return found.map { TemplateSuggestion(insert: $0.token.key, title: $0.token.title, detail: $0.source, closes: false) }
        }
        var values: [(key: String, title: String, sample: String, source: String)] = widget.params.map {
            (key: "param." + $0.key, title: $0.label, sample: $0.value, source: L("Настройки виджета"))
        }
        var sources: [(prefix: String, title: String)] = widget.params.isEmpty ? [] : [(prefix: "param", title: L("Настройки виджета"))]
        for source in hub.sources {
            sources.append((prefix: source.prefix, title: source.title))
            for token in source.tokens where !Self.isSeries(token.key) {
                values.append((key: token.key, title: token.title, sample: token.sample, source: source.title))
            }
        }
        return TemplateSuggestions.matches(completion, values: values, sources: sources)
    }

    /// Histories go to charts by name, not into text.
    static func isSeries(_ key: String) -> Bool {
        key.hasSuffix(".history") || key.hasSuffix(".bands") || key.contains(".series") || DataHub.shared.sampleOnlyContext.series[key] != nil
    }

    private var unknownNames: [String] {
        guard mode == .template, text.contains("{{") else { return [] }
        let hub = DataHub.shared
        let known = Set(hub.sources.flatMap { $0.tokens.map(\.key) })
        return TemplateSuggestions.unknown(in: text, known: known, params: Set(widget.params.map(\.key)))
    }

    var body: some View {
        let active = completion
        let list = active.map(suggestions) ?? []
        VStack(alignment: .leading, spacing: 4) {
            field
                .focused($focused)
                .onChange(of: text) { _, _ in
                    dismissed = false
                    highlighted = 0
                }
                .onKeyPress(.downArrow) { move(1, list) }
                .onKeyPress(.upArrow) { move(-1, list) }
                .onKeyPress(.tab) { accept(list, active) }
                .onKeyPress(.return) { accept(list, active) }
                .onKeyPress(.escape) {
                    guard !list.isEmpty else { return .ignored }
                    dismissed = true
                    return .handled
                }
            if let active, !list.isEmpty {
                suggestionList(list, active)
            } else if !focused || active == nil, let first = unknownNames.first {
                Label("Значения «\(first)» нет. Наберите {{ — появится список того, что есть.", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var field: some View {
        if multiline {
            TextField(prompt, text: $text, selection: $selection, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? .callout.monospaced() : .body)
        } else {
            TextField(prompt, text: $text, selection: $selection)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? .callout.monospaced() : .body)
        }
    }

    private func suggestionList(_ list: [TemplateSuggestion], _ active: TemplateCompletion) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                            row(item, selected: index == highlighted)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture { insert(item, active) }
                        }
                    }
                }
                .frame(maxHeight: min(CGFloat(list.count) * 34, 204))
                .onChange(of: highlighted) { _, new in proxy.scrollTo(new) }
            }
            Divider()
            Text(active.kind == .filter ? "Фильтр меняет вид значения. ↑ ↓ — выбрать, Return — вставить."
                                        : "↑ ↓ — выбрать, Return или Tab — вставить, Esc — скрыть. После значения можно поставить | и выбрать фильтр.")
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator))
    }

    private func row(_ item: TemplateSuggestion, selected: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.insert).font(.callout.monospaced()).lineLimit(1)
                Text(verbatim: item.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(verbatim: item.detail).font(.caption.monospaced()).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .background(selected ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.clear))
    }

    private func move(_ step: Int, _ list: [TemplateSuggestion]) -> KeyPress.Result {
        guard !list.isEmpty else { return .ignored }
        highlighted = (highlighted + step + list.count) % list.count
        return .handled
    }

    private func accept(_ list: [TemplateSuggestion], _ active: TemplateCompletion?) -> KeyPress.Result {
        guard let active, list.indices.contains(highlighted) else { return .ignored }
        insert(list[highlighted], active)
        return .handled
    }

    private func insert(_ item: TemplateSuggestion, _ active: TemplateCompletion) {
        if mode == .series {
            text = item.insert
            selection = TextSelection(insertionPoint: text.endIndex)
            dismissed = true
            return
        }
        let result = active.apply(item, to: text)
        text = result.text
        selection = TextSelection(insertionPoint: result.cursor)
        highlighted = 0
        focused = true
    }
}
