import SwiftUI
import UniformTypeIdentifiers

/// The "ИИ-студия" screen: a picture by description, a widget by description, a picture from a file.
struct AIStudioView: View {
    @Bindable private var model = AIStudioModel.shared
    @State private var dropTargeted = false

    var body: some View {
        Screen(L("ИИ-студия"), subtitle: L("Картинки и виджеты для бара: по описанию или из файла")) {
            Picker("Раздел", selection: $model.tab) {
                ForEach(AIStudioModel.Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)

            switch model.tab {
            case .picture: AIPictureTab(model: model)
            case .widget: AIWidgetTab(model: model)
            case .importing: AIImportTab(model: model)
            }

            if model.tab != .widget { AIHistoryStrip(model: model) }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { model.handleDrop($0) }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay { Label("Отпустите, чтобы превратить картинку в точки", systemImage: "square.and.arrow.down").font(.title3) }
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Shared pieces

/// A running request: what is happening, for how long, and a way to stop it.
private struct AIBusyRow: View {
    let status: String
    let started: Date?
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(status)
            if let started {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text("\(max(0, Int(timeline.date.timeIntervalSince(started)))) с")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Отменить", action: cancel)
        }
    }
}

/// An error in plain words: what happened, what to do, and the server's own words in small print.
private struct AIErrorBox: View {
    let error: AIError

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(error.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            if !error.hint.isEmpty { Text(error.hint) }
            if !error.detail.isEmpty {
                Text(L("Ответ сервера: ") + error.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if error.kind == .noKey || error.kind == .badKey || error.kind == .modelMissing {
                SettingsLink { Text("Открыть настройки") }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Which provider does the work, which model it will use, and what is missing when it is not ready.
private struct AIProviderRow: View {
    let title: String
    @Binding var provider: AIProviderID
    /// The model that will be asked, as a name for the user.
    let modelName: String

    var body: some View {
        let settings = AISettings.shared
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker(title, selection: $provider) {
                    ForEach(AIProviderID.allCases) { Text($0.title).tag($0) }
                }
                .frame(maxWidth: 380)
                Spacer()
            }
            if settings.isConfigured(provider) {
                HStack(spacing: 6) {
                    Text("Модель: \(modelName).").foregroundStyle(.secondary)
                    SettingsLink { Text("Изменить в настройках") }.buttonStyle(.link)
                }
                .font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Для \(provider.shortTitle) нужен ключ API.", systemImage: "key")
                        .foregroundStyle(.orange)
                    if provider == .openai {
                        Text("Войти через подписку ChatGPT нельзя: OpenAI не разрешает это сторонним программам. Ключ API создаётся отдельно на platform.openai.com и оплачивается отдельно от подписки. Без ключа можно сделать картинку в приложении ChatGPT и перетащить файл в это окно — раздел «Импорт».")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SettingsLink { Text("Вставить ключ в настройках") }
                }
            }
        }
    }

    /// The text model's name for the user; LM Studio without a pick takes the first suitable one.
    static func textModelName(_ id: AIProviderID) -> String {
        let name = AISettings.shared.textModel(id)
        return name.isEmpty ? L("первая подходящая из загруженных в LM Studio") : name
    }
}

// MARK: - Picture

private struct AIPictureTab: View {
    @Bindable var model: AIStudioModel

    var body: some View {
        @Bindable var settings = AISettings.shared
        let provider = settings.pictureProvider
        let method = model.method(for: provider)

        Card(L("Что нарисовать"), symbol: "paintbrush.pointed") {
            TextField("Описание", text: $model.picturePrompt, prompt: Text(L("Например: рыжий кот спит, пиксель-арт")), axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.generatePicture() }

            AIProviderRow(title: L("Кто рисует"), provider: $settings.pictureProvider,
                          modelName: method == .imageModel ? settings.resolvedImageModel : AIProviderRow.textModelName(provider))

            if provider.makesImages {
                Picker("Способ", selection: Binding(get: { model.method(for: provider) }, set: { model.setMethod($0, for: provider) })) {
                    ForEach(PictureMethod.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 380)
            }
            Text(method == .imageModel
                 ? "Модель рисует большую картинку, а приложение уменьшает её до точек бара. Лучше для сцен на весь экран."
                 : "Текстовая модель сразу пишет картинку по точкам. Лучше для значков; так рисуют Claude и модели в LM Studio.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 16) {
                Picker("Размер", selection: $model.pictureTarget) {
                    ForEach(PixelTarget.allCases) { Text($0.title).tag($0) }
                }
                .frame(maxWidth: 260)
                Stepper("Цветов: \(model.pictureColors)", value: $model.pictureColors, in: 2...16)
                    .fixedSize()
                Toggle("Можно надписи", isOn: $model.allowText)
                    .help("Без этого модель просят рисовать без букв и цифр: на 16 точках в высоту они редко читаются.")
                Spacer()
            }
            HStack(spacing: 16) {
                Toggle("Анимация", isOn: $model.animated)
                    .help("Короткий зацикленный мультик из нескольких кадров вместо неподвижной картинки.")
                if model.animated {
                    Stepper("Кадров: \(model.frameCount)", value: $model.frameCount, in: 2...12).fixedSize()
                    Stepper("Скорость: \(Int(model.framesPerSecond)) кадр/с", value: $model.framesPerSecond, in: 1...15, step: 1).fixedSize()
                }
                Spacer()
            }
            if model.animated {
                Text(method == .imageModel
                     ? "Модель рисует все кадры на одном листе, приложение режет его на кадры. Модели для картинок хуже держат одинаковый рисунок из кадра в кадр: если герой «прыгает», попробуйте способ «По точкам» — для небольших размеров он обычно даёт более чистую петлю."
                     : "Модель пишет все кадры сразу, с одной палитрой. Чем больше кадров и шире картинка, тем длиннее ответ и тем чаще модель ошибается: начните с 3–4 кадров.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if method == .imageModel {
                Picker("Качество большой картинки", selection: $model.quality) {
                    Text("Низкое — дешевле, для бара хватает").tag("low")
                    Text("Среднее").tag("medium")
                    Text("Высокое — дороже и дольше").tag("high")
                }
                .frame(maxWidth: 460)
            }

            if let status = model.pictureStatus {
                AIBusyRow(status: status, started: model.pictureStarted) { model.cancelPicture() }
            } else {
                HStack(spacing: 12) {
                    Button(model.picture.buffer == nil ? "Нарисовать" : L("Нарисовать ещё раз")) { model.generatePicture() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(model.picturePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if model.picture.buffer != nil {
                        Text("Прежняя картинка останется в истории.").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if let error = model.pictureError { AIErrorBox(error: error) }
        }

        PictureResultView(model: model, draft: model.picture)
    }
}

// MARK: - Result of a picture: preview, conversion, pixel editor, actions

private struct PictureResultView: View {
    let model: AIStudioModel
    @Bindable var draft: PictureDraft

    @State private var playing = true

    var body: some View {
        if let buffer = draft.buffer {
            Card(draft.isAnimated ? L("Результат: анимация") : L("Результат"), symbol: draft.isAnimated ? "film" : "square.grid.3x3.fill") {
                if let animation = draft.animation, playing {
                    TimelineView(.periodic(from: .now, by: max(0.03, draft.frameSeconds / 2))) { timeline in
                        preview(animation.frame(at: timeline.date.timeIntervalSinceReferenceDate))
                    }
                } else {
                    preview(buffer)
                }
                if draft.isAnimated { frameStrip }
                HStack(spacing: 6) {
                    Text("\(buffer.width)×\(buffer.height) точек, цветов: \(buffer.colorCount).")
                    if draft.isAnimated { Text("Кадров: \(draft.frames.count).") }
                    if draft.edited { Text("Есть правки по точкам.") }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                ForEach(draft.notes, id: \.self) { note in
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
            }
            if draft.source != nil { ConversionCard(draft: draft) }
            if !(draft.isAnimated && playing) { PixelEditorCard(draft: draft) }
            actions(buffer)
        }
    }

    /// Thumbnails of the frames, playback and the per-frame buttons.
    private var frameStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(draft.frames.enumerated()), id: \.offset) { index, frame in
                        Button {
                            draft.frameIndex = index
                            playing = false
                        } label: {
                            VStack(spacing: 2) {
                                PixelPreview(buffer: frame.flattened(), scale: frame.width > 36 ? 2 : (frame.width > 16 ? 3 : 4), dots: false)
                                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(index == draft.frameIndex && !playing ? Color.accentColor : .clear, lineWidth: 2))
                                Text("\(index + 1)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 4)
            }
            HStack(spacing: 10) {
                Button(playing ? "Пауза" : L("Играть"), systemImage: playing ? "pause.fill" : "play.fill") { playing.toggle() }
                Divider().frame(height: 18)
                Button("Дублировать кадр", systemImage: "plus.square.on.square") { playing = false; draft.duplicateFrame() }
                    .labelStyle(.iconOnly).help("Вставить копию выбранного кадра после него")
                Button("Удалить кадр", systemImage: "trash") { playing = false; draft.deleteFrame() }
                    .labelStyle(.iconOnly).help("Удалить выбранный кадр").disabled(draft.frames.count < 2)
                Button("Кадр раньше", systemImage: "arrow.left") { playing = false; draft.moveFrame(by: -1) }
                    .labelStyle(.iconOnly).help("Передвинуть выбранный кадр ближе к началу").disabled(draft.frameIndex == 0)
                Button("Кадр позже", systemImage: "arrow.right") { playing = false; draft.moveFrame(by: 1) }
                    .labelStyle(.iconOnly).help("Передвинуть выбранный кадр ближе к концу").disabled(draft.frameIndex >= draft.frames.count - 1)
                Divider().frame(height: 18)
                Text("Скорость")
                Slider(value: Binding(get: { 1 / max(0.03, draft.frameSeconds) }, set: { draft.frameSeconds = 1 / max(1, $0) }), in: 1...15, step: 1)
                    .frame(width: 140)
                Text("\(Int((1 / max(0.03, draft.frameSeconds)).rounded())) кадр/с").monospacedDigit().foregroundStyle(.secondary)
            }
            Text(playing ? "Щёлкните по кадру, чтобы остановить и править его по точкам ниже." : String(localized: "Правки ниже относятся к кадру \(draft.frameIndex + 1)."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func preview(_ buffer: PixelBuffer) -> some View {
        if buffer.width == PageRenderer.width, buffer.height == PageRenderer.height {
            BarPreview(buffer: buffer.flattened(), scale: 8)
        } else {
            HStack(alignment: .center, spacing: 28) {
                PixelPreview(buffer: buffer.flattened(), scale: buffer.width <= 16 ? 12 : 9)
                VStack(alignment: .leading, spacing: 6) {
                    BarPreview(buffer: buffer.flattened().centered(width: PageRenderer.width, height: PageRenderer.height, fill: .black), scale: 4)
                    Text("Так это выглядит на экране бара").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func actions(_ buffer: PixelBuffer) -> some View {
        Card(L("Что сделать с картинкой"), symbol: "square.and.arrow.down") {
            HStack {
                Text("Название")
                TextField("Название", text: $draft.name)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { showButton; pictureButton; iconButton(buffer); widgetButton; gifButton }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { showButton; pictureButton }
                    HStack(spacing: 10) { iconButton(buffer); widgetButton; gifButton }
                }
            }
            if let note = model.actionNote {
                Label(note, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var showButton: some View {
        Button("Показать на баре", systemImage: "play.rectangle") { model.showOnBar(draft) }
            .help("Показывает картинку на экране бара 10 секунд, анимацию — несколько кругов. Картинка меньше экрана встаёт по центру.")
    }

    @ViewBuilder private var gifButton: some View {
        if draft.isAnimated {
            Button("Экспорт GIF…", systemImage: "square.and.arrow.up") { model.exportGIF(draft) }
                .help("Сохраняет анимацию в файл GIF, увеличенную в 8 раз, чтобы её можно было посмотреть где угодно.")
        }
    }

    private var pictureButton: some View {
        Button("Сохранить как картинку", systemImage: "photo") { model.saveAsPicture(draft) }
            .help("Картинка появится в списке сохранённых и подойдёт для слоя «Картинка» в виджете.")
    }

    @ViewBuilder private func iconButton(_ buffer: PixelBuffer) -> some View {
        if buffer.width <= 24 {
            Button("Сохранить как значок", systemImage: "star.square") { model.saveAsIcon(draft) }
                .help(draft.isAnimated ? "Значки не двигаются: сохранится только первый кадр."
                                       : "Значок появится в списке значков под этим названием.")
        }
    }

    private var widgetButton: some View {
        Button("Сделать виджет", systemImage: "rectangle.3.group") { model.makeWidget(draft) }
            .help("Создаёт в библиотеке виджет, который показывает эту картинку в любом из трёх размеров.")
    }
}

/// The settings between the big picture and the LED pixels. Every change is converted again at once.
private struct ConversionCard: View {
    @Bindable var draft: PictureDraft

    var body: some View {
        Card(L("Как превратить в точки"), symbol: "slider.horizontal.3") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text("Размер")
                    Picker("Размер", selection: $draft.target) {
                        ForEach(PixelTarget.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
                GridRow {
                    Text("Кадр")
                    Picker("Кадр", selection: $draft.options.fit) {
                        ForEach(ConversionOptions.Fit.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                    .help("Заполнить — картинка занимает всё место, лишнее обрезается. Вписать — видна целиком, по краям пусто. Растянуть — сжимается по форме.")
                }
                GridRow {
                    Text("Фон")
                    Picker("Фон", selection: $draft.options.background) {
                        ForEach(ConversionOptions.Background.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                    .help("В чёрный — точки фона не горят. Прозрачный — под картинкой видны другие слои виджета.")
                }
                slider(L("Порог фона"), $draft.options.threshold, 0...1)
                    .help("Насколько точка должна отличаться от фона, чтобы остаться в картинке.")
                slider(L("Приближение"), $draft.options.zoom, 0.5...4)
                slider(L("Сдвиг вбок"), $draft.options.offsetX, -1...1)
                slider(L("Сдвиг вверх-вниз"), $draft.options.offsetY, -1...1)
                slider(L("Резкость"), $draft.options.sharpen, 0...1)
                slider(L("Контраст"), $draft.options.contrast, 0...1)
                slider(L("Насыщенность"), $draft.options.saturation, 0...1)
                GridRow {
                    Text("Цвета")
                    Stepper(draft.options.colors == 0 ? "Без ограничения" : String(localized: "Не больше \(draft.options.colors)"), value: colors, in: 0...32)
                        .fixedSize()
                }
            }
            Toggle("Обрезать пустые поля вокруг рисунка", isOn: $draft.options.trim)
            HStack {
                Button("Вернуть обычные настройки") { draft.options = .preferred(for: draft.target) }
                if draft.edited {
                    Text("Правки по точкам пропадут при смене настроек; вернуть их можно кнопкой «Отменить правку».")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 0 = no limit, otherwise at least two colors: the stepper skips 1.
    private var colors: Binding<Int> {
        Binding(get: { draft.options.colors }, set: { new in
            let old = draft.options.colors
            draft.options.colors = new == 1 ? (old == 0 ? 2 : 0) : new
        })
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        GridRow {
            Text(title)
            Slider(value: value, in: range).frame(maxWidth: 320)
        }
    }
}

/// A tiny pixel editor: click or drag to paint single LEDs.
private struct PixelEditorCard: View {
    @Bindable var draft: PictureDraft
    @State private var color = Color.white
    @State private var tool = Tool.brush
    @State private var stroking = false

    enum Tool: String, CaseIterable, Identifiable {
        case brush, eraser, pipette
        var id: String { rawValue }
        var title: String {
            switch self {
            case .brush: L("Кисть")
            case .eraser: L("Ластик")
            case .pipette: L("Пипетка")
            }
        }
    }

    var body: some View {
        if let buffer = draft.buffer {
            let scale = Self.scale(for: buffer)
            Card(L("Правка по точкам"), symbol: "pencil.tip") {
                PixelPreview(buffer: buffer, scale: scale, dots: false, showGrid: true)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                let x = Int((value.location.x / scale).rounded(.down)), y = Int((value.location.y / scale).rounded(.down))
                                if !stroking {
                                    stroking = true
                                    if tool != .pipette { draft.beginStroke() }
                                }
                                touch(x, y)
                            }
                            .onEnded { _ in
                                stroking = false
                                if tool == .pipette { tool = .brush }
                            }
                    )
                HStack(spacing: 12) {
                    Picker("Инструмент", selection: $tool) {
                        ForEach(Tool.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    ColorPicker("Цвет кисти", selection: $color, supportsOpacity: false)
                        .labelsHidden()
                        .help("Цвет кисти")
                    HStack(spacing: 4) {
                        ForEach(draft.palette, id: \.self) { swatch in
                            Button {
                                color = Color(swatch)
                                tool = .brush
                            } label: {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(swatch))
                                    .frame(width: 18, height: 18)
                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.primary.opacity(0.25), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .help("Цвет из картинки: \(swatch.hex)")
                        }
                    }
                    Spacer()
                    Button("Отменить правку", systemImage: "arrow.uturn.backward") { draft.undo() }
                        .disabled(!draft.canUndo)
                }
                Text("Щёлкните по точке или ведите мышью. Ластик гасит точки, пипетка берёт цвет из картинки.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Points per LED: as big as fits a 640-point row, at most 22.
    static func scale(for buffer: PixelBuffer) -> CGFloat {
        min(22, (640 / CGFloat(max(1, buffer.width))).rounded(.down))
    }

    private func touch(_ x: Int, _ y: Int) {
        guard let buffer = draft.buffer, x >= 0, y >= 0, x < buffer.width, y < buffer.height else { return }
        switch tool {
        case .brush:
            draft.paint(x: x, y: y, color.rgba)
        case .eraser:
            // Pictures with a see-through background stay see-through where erased.
            draft.paint(x: x, y: y, buffer.pixels.contains { $0.a == 0 } ? .clear : RGBA(0, 0, 0))
        case .pipette:
            let p = buffer[x, y]
            if p.a > 0 { color = Color(RGBA(p.r, p.g, p.b)) }
        }
    }
}

// MARK: - Widget

private struct AIWidgetTab: View {
    @Bindable var model: AIStudioModel

    private static let examples = [
        L("Время до пятницы и процент рабочей недели"),
        L("Крупные часы с секундами и дата под ними"),
        L("Загрузка процессора числом и графиком"),
    ]

    var body: some View {
        @Bindable var settings = AISettings.shared
        Card(L("Что должен показывать виджет"), symbol: "wand.and.stars") {
            TextField("Описание", text: $model.widgetPrompt, prompt: Text(L("Например: время до пятницы и процент рабочей недели")), axis: .vertical)
                .lineLimit(2...6)
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.generateWidget() }
            VStack(alignment: .leading, spacing: 3) {
                Text("Примеры — щёлкните, чтобы подставить:").font(.callout).foregroundStyle(.secondary)
                ForEach(Self.examples, id: \.self) { example in
                    Button(example) { model.widgetPrompt = example }
                        .buttonStyle(.link)
                        .font(.callout)
                }
            }
            AIProviderRow(title: L("Кто придумывает"), provider: $settings.widgetProvider,
                          modelName: AIProviderRow.textModelName(settings.widgetProvider))
            Text("Модель получает список данных, которые приложение умеет показывать, и собирает из них виджет для трёх размеров. Данных, которых в приложении нет, она добавить не может.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let status = model.widgetStatus {
                AIBusyRow(status: status, started: model.widgetStarted) { model.cancelWidget() }
            } else {
                Button(model.widgetResult == nil ? "Придумать виджет" : L("Придумать заново")) { model.generateWidget() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.widgetPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = model.widgetError { AIErrorBox(error: error) }
        }

        if let result = model.widgetResult {
            WidgetResultCard(model: model, result: result)
        }
    }
}

private struct WidgetResultCard: View {
    let model: AIStudioModel
    let result: WidgetGeneration
    @State private var started = Date()
    @State private var showAnswer = false

    var body: some View {
        Card(L("Результат"), symbol: "rectangle.3.group") {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.widget.name).font(.title3.bold())
                if !result.widget.summary.isEmpty { Text(result.widget.summary).foregroundStyle(.secondary) }
            }

            // Redrawn twice a second with sample data, so clocks tick and blinking layers blink.
            TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
                let context = DataHub.shared.sampleContext
                let time = timeline.date.timeIntervalSince(started)
                HStack(alignment: .bottom, spacing: 16) {
                    ForEach(WidgetSize.allCases) { size in
                        VStack(alignment: .leading, spacing: 6) {
                            PixelPreview(buffer: WidgetRenderer.render(result.widget, size: size, ctx: context,
                                                                       params: result.widget.defaultParams, time: time).flattened(), scale: 4)
                            Text("\(size.title) · \(size.width)×\(WidgetSize.height)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if result.problems.isEmpty {
                Label(result.attempts > 1 ? "Проверка пройдена со второй попытки: модель исправила свои ошибки." : L("Проверка пройдена: все три размера рисуются, данные и значки существуют."),
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Модель исправила не всё. Виджет можно сохранить и поправить в редакторе:", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    ForEach(result.problems) { problem in
                        Text("• " + problem.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            HStack(spacing: 10) {
                Button("Сохранить в библиотеку", systemImage: "tray.and.arrow.down") { model.saveWidget() }
                    .buttonStyle(.borderedProminent)
                if AIModule.openInEditor != nil {
                    Button("Открыть в редакторе", systemImage: "square.and.pencil") { model.openWidgetInEditor() }
                }
                if model.savedWidgetID != nil {
                    Label("Сохранён в библиотеку виджетов.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
            }

            DisclosureGroup("Ответ модели", isExpanded: $showAnswer) {
                ScrollView {
                    Text(result.answer)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
            }
        }
    }
}

// MARK: - Import

private struct AIImportTab: View {
    let model: AIStudioModel
    @State private var choosing = false

    var body: some View {
        @Bindable var draft = model.imported
        Card(L("Картинка из файла"), symbol: "square.and.arrow.down.on.square") {
            Text("Перетащите файл с картинкой в это окно, выберите файл или вставьте картинку из буфера обмена. Приложение превратит её в точки бара; ИИ и ключи для этого не нужны. Анимированный GIF станет анимацией.")
                .fixedSize(horizontal: false, vertical: true)
            Stepper("Из длинного GIF брать не больше кадров: \(model.importMaxFrames)", value: Binding(get: { model.importMaxFrames }, set: { model.importMaxFrames = $0 }), in: 2...48)
                .fixedSize()
                .help("Кадры берутся равномерно по всей длине, общая длительность сохраняется. Действует на следующий импорт.")
            HStack(spacing: 10) {
                Button("Выбрать файл…", systemImage: "folder") { choosing = true }
                Button("Вставить из буфера", systemImage: "doc.on.clipboard") { model.paste() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                if draft.buffer == nil || draft.source == nil {
                    Picker("Размер", selection: $draft.target) {
                        ForEach(PixelTarget.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 260)
                }
                Spacer()
            }
            Text("Так подходит и картинка из приложения ChatGPT: попросите там, например, «пиксель-арт на чёрном фоне, широкая полоса», сохраните файл и перетащите сюда. Подписка ChatGPT к этому приложению напрямую не подключается — только ключ API.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.importError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { model.importFile(url) }
        }

        PictureResultView(model: model, draft: model.imported)
    }
}

// MARK: - History

/// Recent results as a strip of thumbnails. A click brings a picture back as it was left.
private struct AIHistoryStrip: View {
    let model: AIStudioModel
    @State private var confirmClear = false

    var body: some View {
        let items = model.history.items
        if !items.isEmpty {
            Card(L("История"), symbol: "clock.arrow.circlepath") {
                ScrollView(.horizontal) {
                    HStack(alignment: .bottom, spacing: 14) {
                        ForEach(items) { item in
                            Button { model.open(item) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    if let buffer = model.history.buffer(item.id) {
                                        PixelPreview(buffer: buffer.flattened(), scale: item.target.isIcon ? 4 : 2)
                                            .overlay(alignment: .topTrailing) {
                                                if item.isAnimated {
                                                    Image(systemName: "film").font(.caption2).padding(2).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3)).padding(2)
                                                }
                                            }
                                    }
                                    Text(item.prompt)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .frame(maxWidth: 144, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(Self.details(item))
                            .contextMenu {
                                Button("Открыть") { model.open(item) }
                                Button("Удалить из истории", role: .destructive) { model.history.delete(item.id) }
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                HStack {
                    Text("Хранятся последние \(AIHistoryStore.limit) картинок. Щелчок возвращает картинку вместе с её настройками.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Очистить историю…") { confirmClear = true }
                }
                .confirmationDialog("Удалить все картинки из истории?", isPresented: $confirmClear) {
                    Button("Удалить все", role: .destructive) { model.history.clear() }
                    Button("Оставить", role: .cancel) {}
                } message: {
                    Text("Сохранённые картинки, значки и виджеты останутся.")
                }
            }
        }
    }

    static func details(_ item: AIHistoryItem) -> String {
        var lines = [item.prompt, item.target.title]
        if item.isAnimated { lines.append(String(localized: "Анимация, кадров: \(item.frameCount ?? 0)")) }
        if item.origin == "import" {
            lines.append(L("Из файла"))
        } else {
            let who = AIProviderID(rawValue: item.origin)?.shortTitle ?? item.origin
            lines.append(item.model.isEmpty ? who : "\(who), \(item.model)")
            if let method = item.method { lines.append(String(localized: "Способ: \(method.title)")) }
        }
        lines.append(item.date.formatted(date: .abbreviated, time: .shortened))
        return lines.joined(separator: "\n")
    }
}
