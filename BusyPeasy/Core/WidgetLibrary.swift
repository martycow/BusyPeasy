import Foundation
import Observation

/// All widgets the app knows: the ones shipped in `Presets/Widgets` and the user's own in Application Support.
@Observable
final class WidgetLibrary {
    static let shared = WidgetLibrary()

    private(set) var widgets: [WidgetDefinition] = []
    @ObservationIgnored private var index: [String: Int] = [:]

    private init() { reload() }

    static var userFolder: URL {
        let url = Storage.folder.appendingPathComponent("Widgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func reload() {
        var all: [String: WidgetDefinition] = [:]
        var order: [String] = []
        for url in Storage.presetFiles(in: "Widgets") {
            guard let data = try? Data(contentsOf: url) else { continue }
            // a file holds one widget or a list of widgets
            var list: [WidgetDefinition] = []
            if let many = try? JSONDecoder().decode([WidgetDefinition].self, from: data) {
                list = many
            } else if let one = try? JSONDecoder().decode(WidgetDefinition.self, from: data) {
                list = [one]
            }
            for var w in list {
                w.builtin = true
                Self.localize(&w)
                if all[w.id] == nil { order.append(w.id) }
                all[w.id] = w
            }
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.userFolder, includingPropertiesForKeys: nil)) ?? []
        for url in files.filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: url), var w = try? JSONDecoder().decode(WidgetDefinition.self, from: data) else { continue }
            w.builtin = false
            if all[w.id] == nil { order.append(w.id) }
            all[w.id] = w
        }
        widgets = order.compactMap { all[$0] }
        index = Dictionary(uniqueKeysWithValues: widgets.enumerated().map { ($1.id, $0) })
    }

    /// Built-in widgets are written in Russian. In another language their names, labels, default texts and the
    /// Russian words inside their layers (and conditions that compare with Russian values) are translated on loading.
    static func localize(_ widget: inout WidgetDefinition) {
        guard !Loc.isRussian else { return }
        widget.name = Loc.preset(widget.name)
        widget.category = Loc.preset(widget.category)
        widget.summary = Loc.preset(widget.summary)
        for i in widget.params.indices {
            widget.params[i].label = Loc.preset(widget.params[i].label)
            widget.params[i].value = Loc.preset(widget.params[i].value)
            widget.params[i].options = widget.params[i].options?.map(Loc.preset)
        }
        for (size, layers) in widget.layouts {
            widget.layouts[size] = layers.map { layer in
                var l = layer
                l.text = l.text.map(Loc.preset)
                l.visibleIf = l.visibleIf.map(Loc.preset)
                l.value = l.value.map(Loc.preset)
                l.icon = l.icon.map(Loc.preset)
                l.color = l.color.map(Loc.preset)
                l.color2 = l.color2.map(Loc.preset)
                return l
            }
        }
        widget.alerts = widget.alerts?.map { alert in
            var a = alert
            a.when = Loc.preset(a.when)
            return a
        }
    }

    func widget(_ id: String) -> WidgetDefinition? {
        index[id].map { widgets[$0] }
    }

    var categories: [String] {
        var seen = Set<String>()
        return widgets.map(\.category).filter { seen.insert($0).inserted }
    }

    /// Saves a widget made or changed by the user. A changed built-in widget is saved as the user's copy with the same id.
    func save(_ widget: WidgetDefinition) {
        var w = widget
        w.builtin = false
        guard let data = try? JSONEncoder.pretty.encode(w) else { return }
        try? data.write(to: Self.fileURL(w.id), options: .atomic)
        reload()
    }

    /// Deletes the user's widget, or the user's changes to a built-in one.
    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: Self.fileURL(id))
        reload()
    }

    func isCustomized(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.fileURL(id).path)
    }

    /// A free id made from a name: "My widget" → "user.my-widget".
    func newID(for name: String) -> String {
        let cleaned = String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" })
        let latin = cleaned.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? cleaned
        var base = "user." + latin.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if base == "user." { base = "user.widget" }
        var id = base
        var n = 2
        while widget(id) != nil { id = "\(base)-\(n)"; n += 1 }
        return id
    }

    func importWidget(from url: URL) throws -> WidgetDefinition {
        let data = try Data(contentsOf: url)
        var w = try JSONDecoder().decode(WidgetDefinition.self, from: data)
        if widget(w.id)?.builtin == true || w.id.isEmpty { w.id = newID(for: w.name) }
        save(w)
        return w
    }

    private static func fileURL(_ id: String) -> URL {
        let safe = id.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" ? $0 : "_" }
        return userFolder.appendingPathComponent(String(safe) + ".json")
    }
}
