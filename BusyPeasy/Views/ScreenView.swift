import SwiftUI

/// "Экран": what the bar shows. Pages, their layout, the widgets in the slots and their settings.
struct ScreenView: View {
    private let engine = ScreenEngine.shared
    private let library = WidgetLibrary.shared
    private let hub = DataHub.shared
    @State private var message = ""
    @State private var pickerSlot: Int?

    var body: some View {
        @Bindable var engine = engine
        Screen(L("Экран"), subtitle: L("Страницы с виджетами: один на весь экран, два по половине или три по трети")) {
            VStack(spacing: 14) {
                BarPreview(buffer: engine.frame, scale: 9)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 14) {
                    Toggle("Показывать на баре", isOn: $engine.enabled)
                        .toggleStyle(.switch)
                    Toggle("Листать страницы", isOn: $engine.rotate)
                        .toggleStyle(.switch)
                    Spacer()
                    Button { engine.previous() } label: { Image(systemName: "chevron.left") }
                    Text(engine.showingName).frame(minWidth: 120)
                    Button { engine.next() } label: { Image(systemName: "chevron.right") }
                }
                Text(engine.status).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                if engine.owner == .guest, engine.guestMode == .instead {
                    HStack {
                        Label("Сейчас экран занят музыкой. Страницы вернутся, когда музыка замолчит.", systemImage: "waveform")
                        Spacer()
                        Button("Вернуть страницы сейчас") { engine.dismissGuest() }
                    }
                    .font(.callout)
                    .padding(10)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if engine.owner == .timer {
                    Label("Идёт сессия BUSY: бар показывает свой таймер. Это можно отключить в настройках (⌘,).", systemImage: "timer")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(18)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(alignment: .top, spacing: 18) {
                pagesList.frame(width: 300)
                if engine.pages.indices.contains(engine.currentIndex) {
                    pageEditor(index: engine.currentIndex)
                }
            }

            Card(L("Сообщение на бар"), symbol: "text.bubble") {
                HStack {
                    TextField("Текст, который появится на несколько секунд", text: $message)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(sendMessage)
                    Button("Показать", action: sendMessage).disabled(message.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("Длинный текст прокручивается. Русские буквы работают.").font(.caption).foregroundStyle(.secondary)
            }
        }
        // redraw previews when slow data arrives
        .onChange(of: hub.revision) { _, _ in }
    }

    private func sendMessage() {
        let text = message.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        engine.notify(text, seconds: max(5, Double(text.count) * 0.45))
        message = ""
    }

    // MARK: Pages

    private var pagesList: some View {
        Card(L("Страницы"), symbol: "rectangle.stack") {
            VStack(spacing: 6) {
                ForEach(Array(engine.pages.enumerated()), id: \.element.id) { index, page in
                    Button {
                        engine.currentIndex = index
                    } label: {
                        HStack(spacing: 10) {
                            PixelPreview(buffer: engine.render(page, time: 0).flattened(), scale: 1.5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(page.name).lineLimit(1)
                                Text(page.enabled ? "\(Int(page.duration)) с" : L("выключена")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                        .background(index == engine.currentIndex ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(page.enabled ? 1 : 0.5)
                }
            }
            HStack {
                Menu {
                    ForEach(PageLayout.allCases) { layout in
                        Button { addPage(layout) } label: { Label(layout.title, systemImage: layout.symbol) }
                    }
                } label: {
                    Label("Добавить страницу", systemImage: "plus")
                }
                .fixedSize()
                Spacer()
            }
        }
    }

    private func addPage(_ layout: PageLayout) {
        let page = Page(name: String(localized: "Страница \(engine.pages.count + 1)"), layout: layout, slots: [])
        engine.pages.append(page)
        engine.currentIndex = engine.pages.count - 1
    }

    @ViewBuilder
    private func pageEditor(index: Int) -> some View {
        @Bindable var engine = engine
        let page = engine.pages[index]
        Card(String(localized: "Страница «\(page.name)»"), symbol: "slider.horizontal.3") {
            HStack {
                TextField("Название", text: $engine.pages[index].name).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Picker("Раскладка", selection: Binding(get: { page.layout }, set: { new in
                    engine.pages[index].layout = new
                    engine.pages[index].normalize()
                })) {
                    ForEach(PageLayout.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .frame(maxWidth: 260)
            }
            HStack {
                Toggle("Участвует в показе", isOn: $engine.pages[index].enabled)
                Spacer()
                Text("Держать на экране")
                TextField("", value: $engine.pages[index].duration, format: .number).frame(width: 50).textFieldStyle(.roundedBorder)
                Text("с")
                Stepper("", value: $engine.pages[index].duration, in: 3...3600, step: 5).labelsHidden()
            }

            Divider()

            ForEach(Array(page.layout.sizes.enumerated()), id: \.offset) { slot, size in
                slotEditor(pageIndex: index, slot: slot, size: size)
                if slot < page.layout.sizes.count - 1 { Divider() }
            }

            Divider()
            HStack {
                Button { move(index, by: -1) } label: { Label("Выше", systemImage: "arrow.up") }.disabled(index == 0)
                Button { move(index, by: 1) } label: { Label("Ниже", systemImage: "arrow.down") }.disabled(index == engine.pages.count - 1)
                Spacer()
                Button(role: .destructive) {
                    engine.pages.remove(at: index)
                    engine.currentIndex = max(0, min(index, engine.pages.count - 1))
                } label: { Label("Удалить страницу", systemImage: "trash") }
                .disabled(engine.pages.count <= 1)
            }
        }
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard engine.pages.indices.contains(target) else { return }
        engine.pages.swapAt(index, target)
        engine.currentIndex = target
    }

    @ViewBuilder
    private func slotEditor(pageIndex: Int, slot: Int, size: WidgetSize) -> some View {
        let instance = engine.pages[pageIndex].slots.indices.contains(slot) ? engine.pages[pageIndex].slots[slot] : nil
        let widget = instance.flatMap { library.widget($0.widgetID) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if let widget, let instance {
                    PixelPreview(buffer: WidgetRenderer.render(widget, size: size, ctx: hub.context(for: widget, params: instance.params), params: instance.params, time: 0).flattened(), scale: 4)
                } else {
                    PixelPreview(buffer: PixelBuffer(width: size.width, height: WidgetSize.height, fill: .black), scale: 4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(slotTitle(slot, size)).font(.caption).foregroundStyle(.secondary)
                    Text(widget?.name ?? (instance == nil ? L("Пусто") : L("Виджет не найден"))).font(.headline)
                    if let widget, !widget.summary.isEmpty { Text(widget.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer()
                Button(instance == nil ? "Выбрать виджет" : L("Заменить")) { pickerSlot = slot }
                    .popover(isPresented: Binding(get: { pickerSlot == slot }, set: { if !$0 { pickerSlot = nil } }), arrowEdge: .trailing) {
                        WidgetPicker(size: size) { chosen in
                            engine.pages[pageIndex].slots[slot] = WidgetInstance(widgetID: chosen.id)
                            pickerSlot = nil
                        }
                    }
                if let widget {
                    Button { AppState.shared.edit(widget) } label: { Image(systemName: "pencil") }.help("Изменить виджет в редакторе")
                }
                if instance != nil {
                    Button { engine.pages[pageIndex].slots[slot] = nil } label: { Image(systemName: "xmark") }.help("Убрать виджет из слота")
                }
            }
            if let widget, !widget.params.isEmpty {
                ParamsForm(params: widget.params, values: Binding(
                    get: { engine.pages[pageIndex].slots[slot]?.params ?? [:] },
                    set: { engine.pages[pageIndex].slots[slot]?.params = $0 }
                ))
                .padding(.leading, CGFloat(size.width) * 4 + 12)
            }
        }
    }

    private func slotTitle(_ slot: Int, _ size: WidgetSize) -> String {
        switch size {
        case .full: L("Весь экран")
        case .half: slot == 0 ? L("Левая половина") : L("Правая половина")
        case .third: [L("Левая треть"), L("Средняя треть"), L("Правая треть")][min(slot, 2)]
        }
    }
}

/// Controls for a widget's settings. Values equal to the default are not stored.
struct ParamsForm: View {
    let params: [WidgetParam]
    @Binding var values: [String: String]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(params) { param in
                GridRow {
                    Text(param.label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    control(param)
                }
            }
        }
    }

    private func binding(_ param: WidgetParam) -> Binding<String> {
        Binding(get: { values[param.key] ?? param.value },
                set: { values[param.key] = $0 == param.value ? nil : $0 })
    }

    @ViewBuilder
    private func control(_ param: WidgetParam) -> some View {
        switch param.kind {
        case .color:
            HStack {
                HexColorPicker(title: "", hex: binding(param)).labelsHidden()
                TextField("", text: binding(param)).textFieldStyle(.roundedBorder).frame(width: 90).font(.body.monospaced())
            }
        case .toggle:
            Toggle("", isOn: Binding(get: { ["1", "true", "yes", "on"].contains(binding(param).wrappedValue.lowercased()) },
                                     set: { binding(param).wrappedValue = $0 ? "1" : "0" })).labelsHidden()
        case .choice:
            Picker("", selection: binding(param)) {
                ForEach(param.options ?? [], id: \.self) { Text($0).tag($0) }
            }.labelsHidden().frame(maxWidth: 220)
        case .number:
            TextField("", text: binding(param)).textFieldStyle(.roundedBorder).frame(width: 100)
        case .text:
            TextField("", text: binding(param)).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
        }
    }
}

/// A searchable list of widgets with previews at the size of the slot.
struct WidgetPicker: View {
    let size: WidgetSize
    let onPick: (WidgetDefinition) -> Void
    @State private var query = ""
    private let library = WidgetLibrary.shared
    private let hub = DataHub.shared

    private var filtered: [WidgetDefinition] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return library.widgets.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.category.lowercased().contains(q) || $0.summary.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Найти виджет", text: $query).textFieldStyle(.roundedBorder).padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2, pinnedViews: .sectionHeaders) {
                    let list = filtered
                    ForEach(library.categories.filter { c in list.contains { $0.category == c } }, id: \.self) { category in
                        SwiftUI.Section {
                            ForEach(list.filter { $0.category == category }) { widget in
                                Button { onPick(widget) } label: {
                                    HStack(spacing: 10) {
                                        PixelPreview(buffer: WidgetRenderer.render(widget, size: size, ctx: hub.sampleContext, time: 0).flattened(), scale: 2.5)
                                            .frame(width: 72 * 2.5, alignment: .leading)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(widget.name)
                                            if !widget.summary.isEmpty { Text(widget.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text(category).font(.caption.bold()).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.bar)
                        }
                    }
                }
            }
        }
        .frame(width: 460, height: 420)
    }
}
