import SwiftUI

/// The widget editor: layers on the left, the LED preview in the middle, properties of the chosen layer on the right.
struct EditorView: View {
    @Binding var widget: WidgetDefinition
    @State private var size: WidgetSize = .full
    @State private var selection: String?
    @State private var liveData = false
    @State private var tab = 0
    @State private var dragStart: (x: Int, y: Int)?
    private let hub = DataHub.shared
    private let library = WidgetLibrary.shared

    private var layers: Binding<[Layer]> {
        Binding(get: { widget.layouts[size.rawValue] ?? [] }, set: { widget.layouts[size.rawValue] = $0 })
    }

    private var selectedIndex: Int? { layers.wrappedValue.firstIndex { $0.id == selection } }

    private var context: DataContext {
        liveData ? hub.context(for: widget) : hub.sampleContext
    }

    var body: some View {
        let _ = RenderCounter.hit("EditorView")
        VStack(spacing: 0) {
            header
                .onAppear {
                    if let wanted = AppState.shared.selectLayer {
                        selection = wanted
                        AppState.shared.selectLayer = nil
                    }
                }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                layerList.frame(width: 230)
                Divider()
                GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 16) {
                        canvas(available: geo.size.width - 40)
                        Picker("", selection: $tab) {
                            Text("Виджет").tag(0)
                            Text("Настройки (\(widget.params.count))").tag(1)
                            Text("Звук и индикатор (\(widget.alerts?.count ?? 0))").tag(2)
                        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 460)
                        switch tab {
                        case 1: paramsEditor
                        case 2: alertsEditor
                        default: widgetProperties
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
                }
                .frame(minWidth: 300, maxWidth: .infinity)
                Divider()
                ScrollView {
                    Group {
                        if let i = selectedIndex {
                            LayerInspector(layer: layers[i], widget: widget, size: size)
                        } else {
                            Text("Выберите слой слева или щёлкните по нему на экране.\n\nСлой можно тащить мышью.")
                                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(16)
                }
                .frame(width: 310)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { AppState.shared.editing = nil } label: { Label("Виджеты", systemImage: "chevron.left") }
            TextField("Название", text: $widget.name).textFieldStyle(.roundedBorder).font(.title3).frame(maxWidth: 320)
            Spacer()
            Toggle("Живые данные", isOn: $liveData).toggleStyle(.switch).help(L("Выключено — примерные значения; включено — настоящие"))
            Button("Отмена") { AppState.shared.editing = nil }
            Button("Сохранить") {
                if widget.id.isEmpty { widget.id = library.newID(for: widget.name) }
                library.save(widget)
                AppState.shared.editing = nil
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    // MARK: Layers

    private var layerList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Слои").font(.headline)
                Spacer()
                Menu {
                    ForEach(Layer.Kind.allCases, id: \.self) { kind in
                        Button(kind.title) { add(kind) }
                    }
                } label: { Image(systemName: "plus") }
                .menuIndicator(.hidden).fixedSize()
            }
            .padding(12)
            List(selection: $selection) {
                ForEach(layers.wrappedValue.reversed()) { layer in
                    HStack {
                        Image(systemName: Self.symbol(layer.kind)).foregroundStyle(.secondary).frame(width: 18)
                        Text(Self.title(layer)).lineLimit(1)
                    }
                    .tag(layer.id)
                    .contextMenu {
                        Button("Дублировать") { duplicate(layer) }
                        Button("Выше") { shift(layer, 1) }
                        Button("Ниже") { shift(layer, -1) }
                        Button("Удалить", role: .destructive) { remove(layer) }
                    }
                }
            }
            .listStyle(.sidebar)
            .onDeleteCommand { if let s = selection, let l = layers.wrappedValue.first(where: { $0.id == s }) { remove(l) } }
            Divider()
            Menu("Скопировать слои из…") {
                ForEach(WidgetSize.allCases.filter { $0 != size }) { other in
                    Button("\(other.title) (\(widget.layouts[other.rawValue]?.count ?? 0))") { copyLayers(from: other) }
                }
            }
            .padding(10)
            .help("Берёт слои другого размера и ставит их сюда; потом поправьте положение")
        }
    }

    static func symbol(_ kind: Layer.Kind) -> String {
        switch kind {
        case .text: "textformat"
        case .icon: "star.square"
        case .rect: "rectangle"
        case .bar: "chart.bar.fill"
        case .spark: "chart.xyaxis.line"
        case .image: "photo"
        case .spectrum: "waveform"
        }
    }

    static func title(_ layer: Layer) -> String {
        switch layer.kind {
        case .text: layer.text?.isEmpty == false ? layer.text! : L("Текст")
        case .icon: String(localized: "Значок: \(layer.icon ?? "")")
        case .bar: String(localized: "Шкала: \(layer.value ?? "")")
        case .spark: String(localized: "График: \(layer.series ?? "")")
        case .image: String(localized: "Картинка: \(layer.icon ?? "")")
        default: layer.kind.title
        }
    }

    private func add(_ kind: Layer.Kind) {
        var layer = Layer(kind: kind, x: 1, y: 1)
        switch kind {
        case .text:
            layer.text = L("Текст"); layer.font = size == .third ? .tiny : .small; layer.color = "#FFFFFF"
        case .icon:
            layer.icon = "heart"; layer.color = "#FFFFFF"
        case .rect:
            layer.w = 8; layer.h = 8; layer.color = "#0A84FF"
        case .bar:
            layer.w = size.width - 2; layer.h = 3; layer.y = 12; layer.value = "{{sys.cpu}}"; layer.color = "#34C759"
        case .spark:
            layer.w = size.width - 2; layer.h = 8; layer.y = 7; layer.series = "sys.cpu.history"; layer.color = "#32C8FF"; layer.style = "area"
        case .image:
            layer.x = 0; layer.y = 0; layer.icon = AssetStore.shared.ids.first ?? ""
        case .spectrum:
            layer.x = 0; layer.y = 0; layer.w = size.width; layer.h = 16; layer.color = "#34C759"; layer.color2 = "#FF3B30"; layer.radius = 2
        }
        layers.wrappedValue.append(layer)
        selection = layer.id
    }

    private func duplicate(_ layer: Layer) {
        var copy = layer
        copy.id = UUID().uuidString
        copy.x += 2
        layers.wrappedValue.append(copy)
        selection = copy.id
    }

    private func remove(_ layer: Layer) {
        layers.wrappedValue.removeAll { $0.id == layer.id }
        if selection == layer.id { selection = nil }
    }

    private func shift(_ layer: Layer, _ by: Int) {
        var list = layers.wrappedValue
        guard let i = list.firstIndex(where: { $0.id == layer.id }), list.indices.contains(i + by) else { return }
        list.swapAt(i, i + by)
        layers.wrappedValue = list
    }

    private func copyLayers(from other: WidgetSize) {
        let source = widget.layouts[other.rawValue] ?? []
        let k = Double(size.width) / Double(other.width)
        layers.wrappedValue = source.map { layer in
            var copy = layer
            copy.id = UUID().uuidString
            copy.x = Int((Double(layer.x) * k).rounded())
            if let w = layer.w { copy.w = max(1, Int((Double(w) * k).rounded())) }
            return copy
        }
        selection = nil
    }

    // MARK: Canvas

    /// The LED picture as big as the middle column allows, in whole points per LED.
    private func canvas(available: CGFloat) -> some View {
        let wanted: CGFloat = size == .full ? 10 : (size == .half ? 14 : 16)
        let scale = max(3, min(wanted, (available / CGFloat(size.width)).rounded(.down)))
        return VStack(spacing: 12) {
            Picker("", selection: $size) {
                ForEach(WidgetSize.allCases) { Text("\($0.title) · \($0.width)×16").tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
            .onChange(of: size) { _, _ in selection = nil }

            TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let ctx = context
                let buffer = WidgetRenderer.render(widget, size: size, ctx: ctx, time: time).flattened()
                PixelPreview(buffer: buffer, scale: scale, dots: false, showGrid: true)
                    .overlay(alignment: .topLeading) { selectionOutline(ctx: ctx, time: time, scale: scale) }
                    .gesture(dragGesture(scale: scale, ctx: ctx, time: time))
            }
            HStack(spacing: 14) {
                ForEach(WidgetSize.allCases) { s in
                    VStack(spacing: 3) {
                        WidgetThumb(widget: widget, size: s, scale: 3, live: liveData)
                        Text(s.title).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// Pixels a layer covers, drawn alone.
    private func bounds(of layer: Layer, ctx: DataContext, time: Double) -> CGRect? {
        var solo = PixelBuffer(width: size.width, height: WidgetSize.height)
        var visible = layer
        visible.visibleIf = nil
        visible.blink = nil
        var params = widget.defaultParams
        params.merge([:]) { a, _ in a }
        WidgetRenderer.draw(visible, into: &solo, ctx: ctx, params: params, time: time)
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in 0..<solo.height {
            for x in 0..<solo.width where solo.pixels[y * solo.width + x].a > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    @ViewBuilder
    private func selectionOutline(ctx: DataContext, time: Double, scale: CGFloat) -> some View {
        if let i = selectedIndex, let rect = bounds(of: layers.wrappedValue[i], ctx: ctx, time: time) {
            Rectangle()
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .foregroundStyle(.tint)
                .frame(width: rect.width * scale + 4, height: rect.height * scale + 4)
                .offset(x: rect.minX * scale - 2, y: rect.minY * scale - 2)
                .allowsHitTesting(false)
        }
    }

    private func dragGesture(scale: CGFloat, ctx: DataContext, time: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    // pick the topmost layer under the pointer
                    let px = Int(value.startLocation.x / scale), py = Int(value.startLocation.y / scale)
                    let hit = layers.wrappedValue.reversed().first { layer in
                        guard let r = bounds(of: layer, ctx: ctx, time: time) else { return false }
                        return r.insetBy(dx: -1, dy: -1).contains(CGPoint(x: px, y: py))
                    }
                    if let hit { selection = hit.id }
                    if let i = selectedIndex, hit != nil {
                        dragStart = (layers.wrappedValue[i].x, layers.wrappedValue[i].y)
                    } else {
                        dragStart = (Int.min, 0)
                    }
                }
                guard let start = dragStart, start.x != Int.min, let i = selectedIndex else { return }
                layers.wrappedValue[i].x = start.x + Int((value.translation.width / scale).rounded())
                layers.wrappedValue[i].y = start.y + Int((value.translation.height / scale).rounded())
            }
            .onEnded { _ in dragStart = nil }
    }

    // MARK: Widget properties

    private var widgetProperties: some View {
        Card {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Категория").foregroundStyle(.secondary)
                    TextField("", text: $widget.category).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                }
                GridRow {
                    Text("Описание").foregroundStyle(.secondary)
                    TextField("Одна строка о том, что показывает виджет", text: $widget.summary).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Значок в списке").foregroundStyle(.secondary)
                    HStack {
                        TextField("Имя SF Symbol", text: Binding(get: { widget.symbol ?? "" }, set: { widget.symbol = $0.isEmpty ? nil : $0 }))
                            .textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                        Image(systemName: widget.symbol ?? "square.dashed")
                    }
                }
                GridRow {
                    Text("Обновлять каждые").foregroundStyle(.secondary)
                    HStack {
                        TextField("", value: $widget.refresh, format: .number).textFieldStyle(.roundedBorder).frame(width: 70)
                        Text("с")
                    }
                }
            }
            Text("Данные подставляются в двойных фигурных скобках: {{time.HH}}. Список значений — кнопка «＋ значение» рядом с полем текста.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var paramsEditor: some View {
        Card {
            Text("Настройки — то, что можно менять для каждого места на экране, не открывая редактор: цвет, город, текст. В слоях пишите {{param.ключ}}.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach($widget.params) { $param in
                HStack {
                    TextField("ключ", text: $param.key).textFieldStyle(.roundedBorder).frame(width: 90).font(.body.monospaced())
                    TextField("Название", text: $param.label).textFieldStyle(.roundedBorder)
                    Picker("", selection: $param.kind) {
                        Text("Текст").tag(WidgetParam.Kind.text)
                        Text("Число").tag(WidgetParam.Kind.number)
                        Text("Цвет").tag(WidgetParam.Kind.color)
                        Text("Выбор").tag(WidgetParam.Kind.choice)
                        Text("Да/нет").tag(WidgetParam.Kind.toggle)
                    }.labelsHidden().frame(width: 100)
                    if param.kind == .color {
                        HexColorPicker(title: "", hex: $param.value).labelsHidden()
                    }
                    TextField("По умолчанию", text: $param.value).textFieldStyle(.roundedBorder).frame(width: 120)
                    if param.kind == .choice {
                        TextField("варианты через запятую", text: Binding(
                            get: { (param.options ?? []).joined(separator: ", ") },
                            set: { param.options = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                        )).textFieldStyle(.roundedBorder)
                    }
                    Button { widget.params.removeAll { $0.key == param.key } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            Button {
                var n = widget.params.count + 1
                while widget.params.contains(where: { $0.key == "p\(n)" }) { n += 1 }
                widget.params.append(WidgetParam(key: "p\(n)", label: String(localized: "Настройка \(n)")))
            } label: { Label("Добавить настройку", systemImage: "plus") }
        }
    }

    private var alertsEditor: some View {
        Card {
            Text("Когда условие становится верным, бар проигрывает звук и/или мигает индикатором. Пример условия: {{sys.battery}} < 20")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Binding(get: { widget.alerts ?? [] }, set: { widget.alerts = $0.isEmpty ? nil : $0 })) { $alert in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        TemplateField(L("Условие"), text: $alert.when, widget: widget)
                        TokenMenu(widget: widget) { alert.when += $0 }
                        Button { widget.alerts?.removeAll { $0.id == alert.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                    HStack {
                        Picker("Звук", selection: Binding(get: { alert.sound ?? "" }, set: { alert.sound = $0.isEmpty ? nil : $0 })) {
                            Text("Без звука").tag("")
                            ForEach(SoundLibrary.shared.sounds) { Text($0.name).tag($0.id) }
                        }.frame(maxWidth: 240)
                        Toggle("Индикатор", isOn: Binding(get: { alert.led != nil }, set: { alert.led = $0 ? "#FF3B30" : nil }))
                        if alert.led != nil {
                            HexColorPicker(title: "", hex: Binding(get: { alert.led ?? "#FF3B30" }, set: { alert.led = $0 })).labelsHidden()
                        }
                        Spacer()
                        Text("Не чаще, чем раз в")
                        TextField("", value: Binding(get: { alert.cooldown ?? 60 }, set: { alert.cooldown = $0 }), format: .number).textFieldStyle(.roundedBorder).frame(width: 60)
                        Text("с")
                    }
                }
                Divider()
            }
            Button {
                widget.alerts = (widget.alerts ?? []) + [WidgetAlert(when: "", sound: "beep", led: nil, cooldown: 60)]
            } label: { Label("Добавить реакцию", systemImage: "plus") }
        }
    }
}

/// A menu that inserts `{{key}}` for any value the app knows, grouped by data source.
struct TokenMenu: View {
    let widget: WidgetDefinition
    var onlySeries = false
    let insert: (String) -> Void

    var body: some View {
        Menu {
            if !onlySeries, !widget.params.isEmpty {
                Menu("Настройки виджета") {
                    ForEach(widget.params) { p in
                        Button("\(p.label) — param.\(p.key)") { insert("{{param.\(p.key)}}") }
                    }
                }
                Divider()
            }
            ForEach(DataHub.shared.sources.map { ($0.prefix, $0.title, $0.tokens) }, id: \.0) { _, title, tokens in
                let list = tokens.filter { onlySeries ? $0.key.contains("history") || $0.key.contains("bands") || $0.key.contains("series") : true }
                if !list.isEmpty {
                    Menu(title) {
                        ForEach(list) { token in
                            Button("\(token.title)\(token.sample.isEmpty ? "" : " — \(token.sample)")") {
                                insert(onlySeries ? token.key : "{{\(token.key)}}")
                            }
                        }
                    }
                }
            }
        } label: {
            Label("значение", systemImage: "plus")
        }
        .fixedSize()
        .help("Вставить живое значение")
    }
}
