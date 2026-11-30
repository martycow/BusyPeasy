import SwiftUI

/// Properties of one layer in the widget editor.
struct LayerInspector: View {
    @Binding var layer: Layer
    let widget: WidgetDefinition
    let size: WidgetSize
    @State private var pickingIcon = false

    var body: some View {
        let _ = RenderCounter.hit("LayerInspector")
        VStack(alignment: .leading, spacing: 14) {
            Label(layer.kind.title, systemImage: EditorView.symbol(layer.kind)).font(.headline)

            switch layer.kind {
            case .text: textFields
            case .icon: iconFields
            case .rect: rectFields
            case .bar: barFields
            case .spark: sparkFields
            case .image: imageFields
            case .spectrum: spectrumFields
            }

            group(L("Положение")) {
                HStack {
                    IntField("X", value: $layer.x)
                    IntField("Y", value: $layer.y)
                }
                if layer.kind != .icon && layer.kind != .text {
                    HStack {
                        OptionalIntField(L("Ширина"), value: $layer.w, fallback: size.width)
                        OptionalIntField(L("Высота"), value: $layer.h, fallback: 8)
                    }
                }
            }

            if layer.kind != .image {
                group(layer.kind == .spectrum || layer.kind == .rect && (layer.style ?? "").hasPrefix("gradient") ? L("Цвет начала") : L("Цвет")) {
                    ColorField(text: Binding(get: { layer.color ?? "#FFFFFF" }, set: { layer.color = $0 }), widget: widget)
                }
            }

            group(L("Когда показывать")) {
                HStack(alignment: .top) {
                    TemplateField(L("Всегда"), text: Binding(get: { layer.visibleIf ?? "" }, set: { layer.visibleIf = $0.isEmpty ? nil : $0 }), widget: widget)
                    TokenMenu(widget: widget) { layer.visibleIf = (layer.visibleIf ?? "") + $0 }
                }
                Text("Пусто — всегда. Примеры: {{busy.on}} == 1, {{time.ss}} % 2 == 0. Можно считать: + - * / % и скобки; условия соединяются через && и ||.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle("Мигать", isOn: Binding(get: { layer.blink ?? false }, set: { layer.blink = $0 ? true : nil }))
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            content()
        }
    }

    private var alignPicker: some View {
        Picker("Выравнивание", selection: Binding(get: { layer.align ?? .left }, set: { layer.align = $0 == .left ? nil : $0 })) {
            Image(systemName: "text.alignleft").tag(Layer.Align.left)
            Image(systemName: "text.aligncenter").tag(Layer.Align.center)
            Image(systemName: "text.alignright").tag(Layer.Align.right)
        }.pickerStyle(.segmented).labelsHidden()
    }

    // MARK: Kinds

    private var textFields: some View {
        group(L("Текст")) {
            TemplateField(L("Текст"), text: Binding(get: { layer.text ?? "" }, set: { layer.text = $0 }), widget: widget, multiline: true, monospaced: false)
            Text("Наберите {{ — появится список живых значений: время, погода, загрузка Mac и другие.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TokenMenu(widget: widget) { layer.text = (layer.text ?? "") + $0 }
            Picker("Шрифт", selection: Binding(get: { layer.font ?? .small }, set: { layer.font = $0 })) {
                ForEach(FontID.allCases) { Text($0.title).tag($0) }
            }
            alignPicker
            Text("Без ширины X — это левый край, середина или правый край текста.").font(.caption).foregroundStyle(.secondary)
            OptionalIntField(L("Ширина рамки"), value: $layer.w, fallback: size.width)
            if layer.w != nil {
                Toggle("Прокручивать, если не помещается", isOn: Binding(get: { layer.scroll ?? false }, set: { layer.scroll = $0 ? true : nil }))
            }
        }
    }

    private var iconFields: some View {
        group(L("Значок")) {
            HStack(alignment: .top) {
                TemplateField(L("Имя"), text: Binding(get: { layer.icon ?? "" }, set: { layer.icon = $0 }), widget: widget)
                Button("Выбрать") { pickingIcon = true }
                    .popover(isPresented: $pickingIcon) {
                        IconPicker { name in
                            layer.icon = name
                            pickingIcon = false
                        }
                    }
            }
            Text("Пиксельный значок по имени, любой системный — «sf:имя», или сохранённая картинка — «asset:имя». Имя можно собрать из значения: weather-{{weather.icon}}.")
                .font(.caption).foregroundStyle(.secondary)
            if (layer.icon ?? "").hasPrefix("sf:") {
                OptionalIntField(L("Высота"), value: $layer.h, fallback: 8)
            }
            alignPicker
        }
    }

    private var rectFields: some View {
        group(L("Прямоугольник")) {
            Picker("Вид", selection: Binding(get: { layer.style ?? "fill" }, set: { layer.style = $0 == "fill" ? nil : $0 })) {
                Text("Заливка").tag("fill")
                Text("Рамка").tag("stroke")
                Text("Градиент →").tag("gradient")
                Text("Градиент ↓").tag("gradient_v")
            }
            if (layer.style ?? "fill") == "fill" {
                OptionalIntField(L("Скругление"), value: $layer.radius, fallback: 0)
            }
            if (layer.style ?? "").hasPrefix("gradient") {
                Text("Цвет конца").font(.caption).foregroundStyle(.secondary)
                ColorField(text: Binding(get: { layer.color2 ?? "#000000" }, set: { layer.color2 = $0 }), widget: widget)
            }
        }
    }

    private var barFields: some View {
        group(L("Шкала")) {
            HStack(alignment: .top) {
                TemplateField(L("Значение"), text: Binding(get: { layer.value ?? "" }, set: { layer.value = $0 }), widget: widget)
                TokenMenu(widget: widget) { layer.value = $0 }
            }
            HStack {
                OptionalDoubleField(L("От"), value: $layer.min, fallback: 0)
                OptionalDoubleField(L("До"), value: $layer.max, fallback: 100)
            }
            Picker("Вид", selection: Binding(get: { layer.style ?? "h" }, set: { layer.style = $0 == "h" ? nil : $0 })) {
                Text("Слева направо").tag("h")
                Text("Снизу вверх").tag("v")
                Text("Точки").tag("dots")
                Text("Сегменты").tag("segments")
            }
            if layer.style == "segments" {
                OptionalIntField(L("Сегментов"), value: $layer.radius, fallback: 5)
            }
            Text("Цвет пустой части").font(.caption).foregroundStyle(.secondary)
            ColorField(text: Binding(get: { layer.color2 ?? "#28282C" }, set: { layer.color2 = $0 }), widget: widget)
        }
    }

    private var sparkFields: some View {
        group(L("График")) {
            HStack(alignment: .top) {
                TemplateField(L("История"), text: Binding(get: { layer.series ?? "" }, set: { layer.series = $0 }), widget: widget, mode: .series)
                TokenMenu(widget: widget, onlySeries: true) { layer.series = $0 }
            }
            Picker("Вид", selection: Binding(get: { layer.style ?? "line" }, set: { layer.style = $0 == "line" ? nil : $0 })) {
                Text("Линия").tag("line")
                Text("Столбики").tag("bars")
                Text("Заливка").tag("area")
            }
            HStack {
                OptionalDoubleField(L("Низ"), value: $layer.min, fallback: 0)
                OptionalDoubleField(L("Верх"), value: $layer.max, fallback: 100)
            }
            Text("Без границ график сам подстраивается под данные.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var imageFields: some View {
        group(L("Картинка")) {
            let ids = AssetStore.shared.ids
            if ids.isEmpty {
                Text("Сохранённых картинок пока нет. Их можно сделать в ИИ-студии или импортировать там же.").font(.callout).foregroundStyle(.secondary)
            } else {
                Picker("Картинка", selection: Binding(get: { layer.icon ?? "" }, set: { layer.icon = $0 })) {
                    ForEach(ids, id: \.self) { Text($0).tag($0) }
                }
                if let buffer = AssetStore.shared.buffer(layer.icon ?? "") {
                    PixelPreview(buffer: buffer.flattened(), scale: 3)
                    Text("\(buffer.width)×\(buffer.height)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var spectrumFields: some View {
        group(L("Спектр звука")) {
            OptionalIntField(L("Ширина столбика"), value: $layer.radius, fallback: 2)
            Text("Цвет конца").font(.caption).foregroundStyle(.secondary)
            ColorField(text: Binding(get: { layer.color2 ?? layer.color ?? "#FFFFFF" }, set: { layer.color2 = $0 }), widget: widget)
            Text("Работает, когда включён раздел «Музыка».").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A color as text (hex, name or a value in braces) with a color well next to it.
struct ColorField: View {
    @Binding var text: String
    let widget: WidgetDefinition

    var body: some View {
        HStack(alignment: .top) {
            if !text.contains("{{") {
                HexColorPicker(title: "", hex: $text).labelsHidden()
            }
            TemplateField("#RRGGBB", text: $text, widget: widget)
            Menu {
                Section("Готовые") {
                    ForEach(["white", "red", "orange", "amber", "yellow", "green", "mint", "cyan", "blue", "indigo", "purple", "pink", "gray", "dim"], id: \.self) { name in
                        Button(name) { text = RGBA(hex: name)?.hex ?? name }
                    }
                }
                Section("От значения") {
                    ForEach(DataHub.shared.sources.flatMap(\.tokens).filter { $0.key.lowercased().hasSuffix("color") }) { token in
                        Button(token.title) { text = "{{\(token.key)}}" }
                    }
                    ForEach(widget.params.filter { $0.kind == .color }) { p in
                        Button("Настройка «\(p.label)»") { text = "{{param.\(p.key)}}" }
                    }
                }
                Section("Зелёный → красный по числу 0…100") {
                    ForEach(DataHub.shared.sources.flatMap(\.tokens).filter { Double($0.sample) != nil }.prefix(40)) { token in
                        Button(token.title) { text = "{{\(token.key)|ramp}}" }
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuIndicator(.hidden).fixedSize()
        }
    }
}

struct IntField: View {
    let title: String
    @Binding var value: Int

    init(_ title: String, value: Binding<Int>) {
        self.title = title
        self._value = value
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            TextField("", value: $value, format: .number).textFieldStyle(.roundedBorder).frame(width: 52)
            Stepper("", value: $value, in: -200...200).labelsHidden()
        }
    }
}

/// A number that may be absent: the checkbox turns it on, starting from `fallback`.
struct OptionalIntField: View {
    let title: String
    @Binding var value: Int?
    let fallback: Int

    init(_ title: String, value: Binding<Int?>, fallback: Int) {
        self.title = title
        self._value = value
        self.fallback = fallback
    }

    var body: some View {
        HStack(spacing: 4) {
            Toggle(title, isOn: Binding(get: { value != nil }, set: { value = $0 ? fallback : nil }))
            if value != nil {
                TextField("", value: Binding(get: { value ?? fallback }, set: { value = $0 }), format: .number).textFieldStyle(.roundedBorder).frame(width: 52)
                Stepper("", value: Binding(get: { value ?? fallback }, set: { value = $0 }), in: 0...200).labelsHidden()
            }
        }
    }
}

struct OptionalDoubleField: View {
    let title: String
    @Binding var value: Double?
    let fallback: Double

    init(_ title: String, value: Binding<Double?>, fallback: Double) {
        self.title = title
        self._value = value
        self.fallback = fallback
    }

    var body: some View {
        HStack(spacing: 4) {
            Toggle(title, isOn: Binding(get: { value != nil }, set: { value = $0 ? fallback : nil }))
            if value != nil {
                TextField("", value: Binding(get: { value ?? fallback }, set: { value = $0 }), format: .number).textFieldStyle(.roundedBorder).frame(width: 64)
            }
        }
    }
}

/// A grid of the pixel icons, plus a field for any SF Symbol.
struct IconPicker: View {
    let onPick: (String) -> Void
    @State private var query = ""
    @State private var symbol = ""

    var body: some View {
        let names = IconLibrary.shared.names.filter { query.isEmpty || $0.contains(query.lowercased()) }
        VStack(alignment: .leading, spacing: 10) {
            TextField("Поиск значка", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 6)], spacing: 6) {
                    ForEach(names, id: \.self) { name in
                        Button { onPick(name) } label: {
                            VStack(spacing: 3) {
                                if let buffer = IconLibrary.shared.buffer(name, tint: .white) {
                                    PixelPreview(buffer: buffer, scale: 3.5, dots: false)
                                }
                                Text(name).font(.system(size: 9)).lineLimit(1).foregroundStyle(.secondary)
                            }
                            .frame(width: 54, height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 260)
            Divider()
            HStack {
                TextField("Системный значок, например cloud.sun.fill", text: $symbol).textFieldStyle(.roundedBorder)
                if let preview = IconLibrary.shared.buffer("sf:" + symbol, tint: .white, size: 10) {
                    PixelPreview(buffer: preview, scale: 3, dots: false)
                }
                Button("Взять") { onPick("sf:" + symbol) }.disabled(symbol.isEmpty)
            }
        }
        .padding(12)
        .frame(width: 400)
    }
}
