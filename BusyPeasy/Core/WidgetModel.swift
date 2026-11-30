import Foundation

/// The three widget sizes on the 72×16 front screen.
nonisolated enum WidgetSize: String, Codable, CaseIterable, Sendable, Identifiable {
    case third, half, full

    var id: String { rawValue }
    var width: Int {
        switch self {
        case .third: 24
        case .half: 36
        case .full: 72
        }
    }
    static let height = 16

    var title: String {
        switch self {
        case .third: "1/3"
        case .half: "1/2"
        case .full: L("Весь экран")
        }
    }
}

/// A setting the user can change for one placed widget (city, color, address…).
nonisolated struct WidgetParam: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable { case text, number, color, choice, toggle }

    var key: String
    var label: String
    var kind: Kind = .text
    var value: String = ""
    var options: [String]?

    var id: String { key }

    init(key: String, label: String, kind: Kind = .text, value: String = "", options: [String]? = nil) {
        self.key = key; self.label = label; self.kind = kind; self.value = value; self.options = options
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? key
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .text
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        options = try c.decodeIfPresent([String].self, forKey: .options)
    }
}

/// One drawn thing inside a widget.
nonisolated struct Layer: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case text, icon, rect, bar, spark, image, spectrum

        var title: String {
            switch self {
            case .text: L("Текст")
            case .icon: L("Значок")
            case .rect: L("Прямоугольник")
            case .bar: L("Шкала")
            case .spark: L("График")
            case .image: L("Картинка")
            case .spectrum: L("Спектр звука")
            }
        }
    }

    enum Align: String, Codable, Sendable, CaseIterable { case left, center, right }

    var id: String = UUID().uuidString
    var kind: Kind
    var x: Int = 0
    var y: Int = 0
    var w: Int?
    var h: Int?
    /// Text template for `text` layers.
    var text: String?
    var font: FontID?
    /// Color: "#RRGGBB", a name, or a template that gives one.
    var color: String?
    /// Second color: background of a bar, far end of a gradient.
    var color2: String?
    var align: Align?
    /// Text wider than `w` scrolls.
    var scroll: Bool?
    /// Icon name (template allowed): a built-in pixel icon, "sf:symbol.name", or "asset:<id>".
    var icon: String?
    /// Number template for bars: by default 0…100.
    var value: String?
    var min: Double?
    var max: Double?
    /// Key of a history for `spark` layers.
    var series: String?
    /// bar: "h" | "v" | "dots" | "ring"; spark: "line" | "bars" | "area"; rect: "fill" | "stroke" | "gradient".
    var style: String?
    var radius: Int?
    /// Condition template; the layer is drawn only when it is true.
    var visibleIf: String?
    var blink: Bool?

    init(kind: Kind, x: Int = 0, y: Int = 0, w: Int? = nil, h: Int? = nil) {
        self.kind = kind; self.x = x; self.y = y; self.w = w; self.h = h
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try c.decode(Kind.self, forKey: .kind)
        x = try c.decodeIfPresent(Int.self, forKey: .x) ?? 0
        y = try c.decodeIfPresent(Int.self, forKey: .y) ?? 0
        w = try c.decodeIfPresent(Int.self, forKey: .w)
        h = try c.decodeIfPresent(Int.self, forKey: .h)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        font = try c.decodeIfPresent(FontID.self, forKey: .font)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        color2 = try c.decodeIfPresent(String.self, forKey: .color2)
        align = try c.decodeIfPresent(Align.self, forKey: .align)
        scroll = try c.decodeIfPresent(Bool.self, forKey: .scroll)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        value = try c.decodeIfPresent(String.self, forKey: .value)
        min = try c.decodeIfPresent(Double.self, forKey: .min)
        max = try c.decodeIfPresent(Double.self, forKey: .max)
        series = try c.decodeIfPresent(String.self, forKey: .series)
        style = try c.decodeIfPresent(String.self, forKey: .style)
        radius = try c.decodeIfPresent(Int.self, forKey: .radius)
        visibleIf = try c.decodeIfPresent(String.self, forKey: .visibleIf)
        blink = try c.decodeIfPresent(Bool.self, forKey: .blink)
    }

    /// Every template string of the layer, to find which data it needs.
    var templates: [String] {
        [text, color, color2, icon, value, visibleIf].compactMap { $0 } + (series.map { ["{{\($0)}}"] } ?? [])
    }
}

/// Sound and light reaction of a widget: when `when` becomes true, play a sound and/or blink the LED.
nonisolated struct WidgetAlert: Codable, Hashable, Sendable, Identifiable {
    var id: String = UUID().uuidString
    var when: String
    /// Sound id from the sound library ("stock:…" or "tone:…" or a saved sound name).
    var sound: String?
    /// LED color "#RRGGBB".
    var led: String?
    /// Seconds before the same alert may fire again.
    var cooldown: Double?

    init(when: String, sound: String? = nil, led: String? = nil, cooldown: Double? = nil) {
        self.when = when; self.sound = sound; self.led = led; self.cooldown = cooldown
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        when = try c.decode(String.self, forKey: .when)
        sound = try c.decodeIfPresent(String.self, forKey: .sound)
        led = try c.decodeIfPresent(String.self, forKey: .led)
        cooldown = try c.decodeIfPresent(Double.self, forKey: .cooldown)
    }
}

/// A widget: what to draw at each size, which settings it has, how often it changes.
nonisolated struct WidgetDefinition: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var category: String = L("Разное")
    var summary: String = ""
    /// SF Symbol shown in the library.
    var symbol: String?
    /// Seconds between redraws.
    var refresh: Double = 1
    var params: [WidgetParam] = []
    /// Layers by size: "third", "half", "full".
    var layouts: [String: [Layer]] = [:]
    var alerts: [WidgetAlert]?

    /// True for widgets that ship with the app (not stored in the file).
    var builtin: Bool = false

    enum CodingKeys: String, CodingKey { case id, name, category, summary, symbol, refresh, params, layouts, alerts }

    init(id: String, name: String) {
        self.id = id; self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? L("Разное")
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        refresh = try c.decodeIfPresent(Double.self, forKey: .refresh) ?? 1
        params = try c.decodeIfPresent([WidgetParam].self, forKey: .params) ?? []
        layouts = try c.decodeIfPresent([String: [Layer]].self, forKey: .layouts) ?? [:]
        alerts = try c.decodeIfPresent([WidgetAlert].self, forKey: .alerts)
    }

    /// Layers for a size. When the size was not drawn by the author, the nearest smaller one is used (and centered by the renderer).
    func layers(for size: WidgetSize) -> (layers: [Layer], designed: WidgetSize)? {
        let order: [WidgetSize]
        switch size {
        case .full: order = [.full, .half, .third]
        case .half: order = [.half, .third, .full]
        case .third: order = [.third, .half, .full]
        }
        for s in order {
            if let l = layouts[s.rawValue], !l.isEmpty { return (l, s) }
        }
        return nil
    }

    var supportedSizes: [WidgetSize] { WidgetSize.allCases.filter { !(layouts[$0.rawValue] ?? []).isEmpty } }

    /// Data keys the widget reads, like "weather.temp".
    var dataKeys: Set<String> {
        var out = Set<String>()
        for layers in layouts.values {
            for layer in layers {
                for t in layer.templates { out.formUnion(Template.keys(in: t)) }
            }
        }
        for alert in alerts ?? [] { out.formUnion(Template.keys(in: alert.when)) }
        return out
    }

    /// Data sources the widget reads: the part of each key before the first dot.
    var sources: Set<String> { Set(dataKeys.compactMap { $0.split(separator: ".").first.map(String.init) }) }

    var defaultParams: [String: String] { Dictionary(params.map { ($0.key, $0.value) }) { a, _ in a } }
}

/// A widget placed on a page, with the user's settings for it.
nonisolated struct WidgetInstance: Codable, Hashable, Sendable, Identifiable {
    var id: String = UUID().uuidString
    var widgetID: String
    var params: [String: String] = [:]

    init(widgetID: String, params: [String: String] = [:]) {
        self.widgetID = widgetID; self.params = params
    }
}

nonisolated enum PageLayout: String, Codable, CaseIterable, Sendable, Identifiable {
    case full, halves, thirds

    var id: String { rawValue }
    var sizes: [WidgetSize] {
        switch self {
        case .full: [.full]
        case .halves: [.half, .half]
        case .thirds: [.third, .third, .third]
        }
    }
    var title: String {
        switch self {
        case .full: L("Один на весь экран")
        case .halves: L("Два по 1/2")
        case .thirds: L("Три по 1/3")
        }
    }
    var symbol: String {
        switch self {
        case .full: "rectangle"
        case .halves: "rectangle.split.2x1"
        case .thirds: "rectangle.split.3x1"
        }
    }
}

/// One screen of the BUSY Bar: a layout and the widgets in its slots.
nonisolated struct Page: Codable, Hashable, Sendable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var layout: PageLayout = .full
    var slots: [WidgetInstance?] = [nil]
    /// Seconds on screen before the next page when rotation is on.
    var duration: Double = 15
    var enabled: Bool = true

    init(name: String, layout: PageLayout, slots: [WidgetInstance?]) {
        self.name = name; self.layout = layout
        self.slots = slots
        normalize()
    }

    /// Keeps the slot count equal to what the layout needs.
    mutating func normalize() {
        let need = layout.sizes.count
        if slots.count > need { slots = Array(slots.prefix(need)) }
        while slots.count < need { slots.append(nil) }
    }
}
