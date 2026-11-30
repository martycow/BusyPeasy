import SwiftUI
import UniformTypeIdentifiers

/// "Виджеты": everything that can be put on a page. Built-in widgets and the user's own.
struct LibraryView: View {
    private let library = WidgetLibrary.shared
    private let engine = ScreenEngine.shared
    private let hub = DataHub.shared
    @State private var query = ""
    @State private var category = ""
    @State private var size: WidgetSize = .half
    @State private var importing = false
    @State private var exporting: WidgetDefinition?
    @State private var note: String?

    private var filtered: [WidgetDefinition] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return library.widgets.filter { w in
            (category.isEmpty || w.category == category || (category == "*mine" && !w.builtin))
                && (q.isEmpty || w.name.lowercased().contains(q) || w.summary.lowercased().contains(q) || w.category.lowercased().contains(q) || w.id.contains(q))
        }
    }

    var body: some View {
        Screen(L("Виджеты"), subtitle: String(localized: "\(library.widgets.count) готовых и своих. Любой можно изменить или собрать новый.")) {
            Button { newWidget() } label: { Label("Новый виджет", systemImage: "plus") }.buttonStyle(.borderedProminent)
            Button { importing = true } label: { Label("Импорт", systemImage: "square.and.arrow.down") }
        } content: {
            HStack {
                TextField("Поиск", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                Picker("Категория", selection: $category) {
                    Text("Все").tag("")
                    Text("Мои").tag("*mine")
                    Divider()
                    ForEach(library.categories, id: \.self) { Text($0).tag($0) }
                }.frame(maxWidth: 230)
                Spacer()
                Picker("Размер", selection: $size) {
                    ForEach(WidgetSize.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }

            let list = filtered
            if list.isEmpty {
                EmptyHint(symbol: "square.grid.2x2", title: L("Ничего не нашлось"), message: L("Измените поиск или соберите свой виджет."), actionTitle: L("Новый виджет"), action: newWidget)
            } else {
                let ctx = hub.sampleContext
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(list) { widget in
                        card(widget, ctx)
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let w = try library.importWidget(from: url)
                note = String(localized: "Добавлен виджет «\(w.name)».")
            } catch {
                note = L("Не удалось прочитать файл: это не виджет BusyPeasy.")
            }
        }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting.map(WidgetFile.init), contentType: .json,
                      defaultFilename: exporting?.name ?? "widget") { _ in exporting = nil }
    }

    private func card(_ widget: WidgetDefinition, _ ctx: DataContext) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PixelPreview(buffer: WidgetRenderer.render(widget, size: size, ctx: ctx, time: 0).flattened(), scale: 3.2)
                .frame(maxWidth: .infinity, minHeight: 16 * 3.2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: widget.symbol ?? "square.dashed").foregroundStyle(.tint).frame(width: 18)
                Text(widget.name).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if !widget.builtin {
                    Text("свой").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2).background(.tint.opacity(0.2), in: Capsule())
                }
            }
            Text(widget.summary.isEmpty ? widget.category : widget.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(minHeight: 30, alignment: .top)
            HStack {
                Menu {
                    ForEach(Array(engine.pages.enumerated()), id: \.element.id) { index, page in
                        Menu(page.name) {
                            ForEach(Array(page.layout.sizes.enumerated()), id: \.offset) { slot, slotSize in
                                Button("\(slotName(slot, slotSize))\(page.slots[slot] == nil ? "" : L(" (заменить)"))") {
                                    engine.pages[index].slots[slot] = WidgetInstance(widgetID: widget.id)
                                    engine.currentIndex = index
                                    note = String(localized: "«\(widget.name)» добавлен на страницу «\(page.name)».")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("На новую страницу") {
                        engine.pages.append(Page(name: widget.name, layout: .full, slots: [WidgetInstance(widgetID: widget.id)]))
                        engine.currentIndex = engine.pages.count - 1
                        note = String(localized: "Создана страница «\(widget.name)».")
                    }
                } label: {
                    Label("На экран", systemImage: "plus.rectangle.on.rectangle")
                }
                .fixedSize()
                Spacer()
                Button { AppState.shared.edit(widget) } label: { Image(systemName: "pencil") }.help("Изменить")
                Menu {
                    Button("Дублировать") { duplicate(widget) }
                    Button("Экспорт в файл…") { exporting = widget }
                    if !widget.builtin {
                        Button("Удалить", role: .destructive) { library.delete(widget.id) }
                    } else if library.isCustomized(widget.id) {
                        Button("Вернуть исходный вид", role: .destructive) { library.delete(widget.id) }
                    }
                } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func slotName(_ slot: Int, _ size: WidgetSize) -> String {
        switch size {
        case .full: L("Весь экран")
        case .half: slot == 0 ? L("Левая половина") : L("Правая половина")
        case .third: [L("Левая треть"), L("Средняя треть"), L("Правая треть")][min(slot, 2)]
        }
    }

    private func newWidget() {
        var w = WidgetDefinition(id: library.newID(for: L("Новый виджет")), name: L("Новый виджет"))
        w.category = L("Мои")
        w.symbol = "square.dashed"
        for s in WidgetSize.allCases {
            var text = Layer(kind: .text, x: s.width / 2, y: 5)
            text.text = "{{time.HH}}:{{time.mm}}"
            text.font = s == .third ? .tiny : .small
            text.align = .center
            text.color = "#FFFFFF"
            w.layouts[s.rawValue] = [text]
        }
        AppState.shared.edit(w)
    }

    private func duplicate(_ widget: WidgetDefinition) {
        var copy = widget
        copy.name = widget.name + L(" (копия)")
        copy.id = library.newID(for: copy.name)
        copy.category = L("Мои")
        library.save(copy)
        AppState.shared.edit(copy)
    }
}

/// A widget as a JSON file, for export.
nonisolated struct WidgetFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var widget: WidgetDefinition

    init(_ widget: WidgetDefinition) { self.widget = widget }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        widget = try JSONDecoder().decode(WidgetDefinition.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try JSONEncoder.pretty.encode(widget))
    }
}
