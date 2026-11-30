import SwiftUI

/// The "Музыка" screen: listening, effects, palettes, lamps and the bar's visualiser.
struct MusicView: View {
    @Bindable private var engine = MusicEngine.shared

    var body: some View {
        Screen(L("Музыка"), subtitle: L("Свет и экран бара под звук Mac")) {
            Button {
                engine.toggle()
            } label: {
                Label(engine.isOn ? "Остановить" : L("Слушать"), systemImage: engine.isOn ? "stop.fill" : "play.fill")
                    .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(engine.isOn ? .red : .accentColor)
            .help(engine.isOn ? "Перестать слушать звук и вернуть лампам прежний свет" : L("Начать слушать звук и двигать свет под музыку"))
        } content: {
            MusicSoundCard(engine: engine)
            MusicEffectCard(engine: engine)
            MusicPaletteCard(engine: engine)
            MusicLampsCard(engine: engine)
            MusicScreenCard(engine: engine)
        }
        .onAppear { engine.refreshInputs() }
    }
}

// MARK: Sound

private struct MusicSoundCard: View {
    @Bindable var engine: MusicEngine

    var body: some View {
        Card(L("Звук"), symbol: "waveform") {
            MusicStateLine(engine: engine)

            Picker("Источник", selection: $engine.settings.source) {
                Text("Звук Mac — всё, что сейчас играет").tag(MusicSettings.systemSource)
                Text("Вход по умолчанию (микрофон)").tag(MusicSettings.defaultInputSource)
                if !engine.inputs.isEmpty {
                    Divider()
                    ForEach(engine.inputs) { device in
                        Text(device.name).tag(MusicSettings.inputPrefix + device.uid)
                    }
                }
                if let uid = engine.settings.inputUID, !engine.inputs.contains(where: { $0.uid == uid }) {
                    Text("Отключённое устройство").tag(MusicSettings.inputPrefix + uid)
                }
            }
            .frame(maxWidth: 460)

            Text(engine.settings.usesSystemSound
                 ? "BusyPeasy слышит то же, что идёт в колонки или наушники. Звук никуда не записывается."
                 : "BusyPeasy слушает вход звука. Подходит, если музыка играет не на этом Mac или система не даёт слушать звук Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Toggle("Продолжать слушать после перезапуска BusyPeasy", isOn: $engine.settings.resumeOnLaunch)

            Divider()

            HStack(alignment: .top, spacing: 24) {
                MusicMeters(engine: engine)
                    .frame(minWidth: 220, maxWidth: 320)
                MusicBarPreview(engine: engine)
            }
        }
    }
}

/// One line that says what is going on, plus help when a permission is missing.
private struct MusicStateLine: View {
    var engine: MusicEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatusDot(text: title, color: color)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if engine.permissionHelp != .none, showsSettingsButton {
                Button("Открыть настройки конфиденциальности") { engine.openPermissionSettings() }
            }
        }
    }

    private var title: String {
        switch engine.phase {
        case .off: L("Не слушаю")
        case .starting: L("Подключаюсь к звуку…")
        case .waitingPermission: L("Жду разрешения на микрофон")
        case .waitingForSound: L("Звука пока нет")
        case .listening: String(localized: "Слушаю: \(engine.sourceTitle)")
        case .silent: L("Тишина — музыка не играет")
        case .denied: L("Нет доступа к звуку")
        case .failed: L("Не получилось слушать")
        }
    }

    private var color: Color {
        switch engine.phase {
        case .off: .gray
        case .starting, .waitingPermission: .yellow
        case .waitingForSound: .orange
        case .listening: .green
        case .silent: .blue
        case .denied, .failed: .red
        }
    }

    private var showsSettingsButton: Bool {
        switch engine.phase {
        case .waitingForSound, .denied, .waitingPermission: true
        default: false
        }
    }

    private var detail: String? {
        switch engine.phase {
        case .off:
            return engine.settings.startedOnce
                ? nil
                : L("Нажмите «Слушать». Система один раз спросит разрешение — ответьте «Разрешить».")
        case .starting:
            return nil
        case .waitingPermission:
            return L("Система спрашивает, можно ли BusyPeasy слушать микрофон. Ответьте «Разрешить».")
        case .waitingForSound:
            if engine.settings.usesSystemSound {
                let lead = engine.settings.tapHeardSound
                    ? L("Включите музыку. Если она уже играет, а полоски стоят на месте, проверьте разрешение:")
                    : L("Включите музыку. Если она уже играет, а полоски стоят на месте, у BusyPeasy нет разрешения слушать звук Mac:")
                return lead + L(" Системные настройки → Конфиденциальность и безопасность → Запись экрана и системного аудио → «Только запись системного аудио» → включите BusyPeasy, затем остановите и снова запустите прослушивание.")
            }
            return L("С выбранного входа не приходит звук. Проверьте, что устройство подключено и не заглушено, и что BusyPeasy включён в Системные настройки → Конфиденциальность и безопасность → Микрофон.")
        case .listening:
            return engine.lightsRunning ? L("Лампы следуют за музыкой.") : nil
        case .silent:
            return String(localized: "Когда музыка молчит дольше \(Int(MusicEngine.lightsIdleAfter)) секунд, лампы возвращаются к прежнему свету и снова подхватывают, как только звук вернётся.")
        case .denied(let text), .failed(let text):
            return text
        }
    }
}

/// Live level bars and the tempo.
private struct MusicMeters: View {
    var engine: MusicEngine

    var body: some View {
        let f = engine.live
        VStack(alignment: .leading, spacing: 10) {
            MeterBar(title: L("Громкость"), value: Double(f.level), color: .accentColor)
            MeterBar(title: L("Бас"), value: Double(f.bass), color: .pink)
            MeterBar(title: L("Середина"), value: Double(f.mid), color: .orange)
            MeterBar(title: L("Верх"), value: Double(f.treble), color: .cyan)
            HStack(spacing: 10) {
                Circle()
                    .fill(engine.beatOn ? Color.pink : Color.secondary.opacity(0.25))
                    .frame(width: 12, height: 12)
                Text("Бит")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(f.bpm > 0 ? "\(Int(f.bpm.rounded())) уд/мин" : L("темп пока неизвестен"))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
    }
}

private struct MeterBar: View {
    let title: String
    /// 0…1.
    let value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(color).frame(width: max(0, geo.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 8)
            Text("\(Int((min(1, max(0, value)) * 100).rounded()))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int((value * 100).rounded())) из 100")
    }
}

/// The bar's screen: live while listening, an example otherwise.
private struct MusicBarPreview: View {
    var engine: MusicEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BarPreview(buffer: engine.isListening ? engine.preview : Self.example(engine.settings), scale: 5)
            Text(caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        if !engine.isListening { return L("Пример: так экран бара выглядит под музыку.") }
        return engine.settings.visualizer
            ? L("Это сейчас показывает экран бара.")
            : L("Так выглядел бы экран бара. Показ включается ниже, в «Экран бара».")
    }

    /// A still picture of the chosen style with sample sound.
    static func example(_ settings: MusicSettings) -> PixelBuffer {
        var f = AudioFeatures()
        f.level = 0.62; f.bass = 0.78; f.mid = 0.54; f.treble = 0.31
        f.bands = AudioSource.sampleBands.map { Float($0) }
        f.levelHistory = AudioSource.sampleHistory.map { Float($0 / 100) }
        f.waveform = (0..<AudioFeatures.historyCount).map { i in
            Float(0.6 * sin(Double(i) / 4.5) + 0.25 * sin(Double(i) / 1.3))
        }
        f.beatCount = 1
        f.beatStrength = 0.9
        f.silentFor = 0
        f.heardSignal = true
        var visualizer = Visualizer()
        return visualizer.render(f, style: settings.visualizerStyle, palette: settings.palette.rgba, sinceBeat: 0.06, dt: 0)
    }
}

// MARK: Effect

private struct MusicEffectCard: View {
    @Bindable var engine: MusicEngine

    var body: some View {
        Card(L("Свет"), symbol: "lightbulb.2") {
            Toggle("Управлять лампами под музыку", isOn: $engine.settings.lightsOn)
            Text("Перед началом BusyPeasy запоминает, как горели лампы, и возвращает этот свет, когда вы останавливаете прослушивание или музыка долго молчит.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 6) {
                ForEach(LightEffect.allCases) { effect in
                    EffectRow(effect: effect, selected: engine.settings.effect == effect) {
                        engine.settings.effect = effect
                    }
                }
            }
            .disabled(!engine.settings.lightsOn)

            Divider()

            LabeledSlider(title: L("Чувствительность"), value: $engine.settings.sensitivity, range: 0.4...2.5,
                          text: String(format: "×%.1f", engine.settings.sensitivity),
                          help: L("Больше — лампы сильнее отзываются на негромкие места"))
            LabeledSlider(title: L("Плавность"), value: $engine.settings.smoothness, range: 0...1,
                          text: "\(Int((engine.settings.smoothness * 100).rounded())) %",
                          help: L("Меньше — резкие вспышки, больше — мягкие переходы"))
            LabeledSlider(title: L("Яркость не выше"), value: $engine.settings.maxBrightness, range: 5...100,
                          text: "\(Int(engine.settings.maxBrightness.rounded())) %",
                          help: L("Общий потолок яркости для всех ламп"))
        }
    }
}

private struct EffectRow: View {
    let effect: LightEffect
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: effect.symbol)
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(effect.title).font(.body.weight(.medium))
                    Text(effect.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String
    var help: String = ""
    var titleWidth: CGFloat = 150

    var body: some View {
        HStack(spacing: 12) {
            Text(title).frame(width: titleWidth, alignment: .leading)
            Slider(value: $value, in: range)
                .frame(maxWidth: 360)
                .accessibilityLabel(title)
            Text(text)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .help(help)
    }
}

// MARK: Palette

private struct MusicPaletteCard: View {
    @Bindable var engine: MusicEngine

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)]

    var body: some View {
        Card(L("Палитра"), symbol: "paintpalette") {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(engine.settings.palettes) { palette in
                    PaletteChip(palette: palette, selected: palette.id == engine.settings.palette.id) {
                        engine.settings.paletteID = palette.id
                    }
                }
            }

            Divider()

            if engine.settings.paletteIsUserMade {
                PaletteEditor(engine: engine, palette: engine.settings.palette)
            } else {
                HStack {
                    Text("Готовые палитры не меняются. Чтобы подобрать свои цвета, сделайте копию.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Сделать свою из этой") { engine.duplicatePalette() }
                }
            }
        }
    }
}

private struct PaletteChip: View {
    let palette: Palette
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(Array(palette.rgba.enumerated()), id: \.offset) { _, color in
                        Rectangle().fill(Color(color))
                    }
                }
                .frame(height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(palette.name)
                    .font(.callout)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Палитра \(palette.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Name and colors of a palette the user made.
private struct PaletteEditor: View {
    var engine: MusicEngine
    let palette: Palette

    private static let maxColors = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Название палитры", text: Binding(
                    get: { palette.name },
                    set: { new in engine.updatePalette(palette.id) { $0.name = new } }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                Spacer()
                Button("Ещё одна копия") { engine.duplicatePalette() }
                Button("Удалить палитру", role: .destructive) { engine.deletePalette(palette.id) }
            }

            HStack(spacing: 14) {
                ForEach(Array(palette.colors.enumerated()), id: \.offset) { index, _ in
                    VStack(spacing: 4) {
                        HexColorPicker(title: String(localized: "Цвет \(index + 1)"), hex: Binding(
                            get: { index < palette.colors.count ? palette.colors[index] : "#FFFFFF" },
                            set: { new in engine.updatePalette(palette.id) { if index < $0.colors.count { $0.colors[index] = new } } }
                        ))
                        .labelsHidden()
                        Button {
                            engine.updatePalette(palette.id) { if index < $0.colors.count { $0.colors.remove(at: index) } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(palette.colors.count <= 2)
                        .help("Убрать этот цвет")
                        .accessibilityLabel("Убрать цвет \(index + 1)")
                    }
                }
                if palette.colors.count < Self.maxColors {
                    Button {
                        engine.updatePalette(palette.id) { $0.colors.append($0.colors.last ?? "#FFFFFF") }
                    } label: {
                        Label("Добавить цвет", systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
            Text("Эффекты идут по цветам слева направо. Нужно хотя бы два цвета.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: Lamps

private struct MusicLampsCard: View {
    var engine: MusicEngine
    private var lights = LightsModel.shared

    init(engine: MusicEngine) { self.engine = engine }

    var body: some View {
        Card(L("Лампы"), symbol: "lamp.table") {
            if lights.lights.isEmpty {
                EmptyHint(symbol: "lightbulb.slash", title: L("Ламп пока нет"),
                          message: lights.scanning ? L("Ищу лампы в сети…") : L("Найдите лампы в разделе «Свет» — после этого они появятся здесь."))
            } else {
                Text("Порядок ламп важен для «Бегущего огня» и «Спектра»: расставьте их так, как они стоят в комнате.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                let ids = engine.settings.ordered(lights.lights.map(\.id))
                VStack(spacing: 0) {
                    ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                        if let light = lights.lights.first(where: { $0.id == id }) {
                            if index > 0 { Divider().padding(.vertical, 8) }
                            LampRow(engine: engine, light: light, online: lights.online.contains(id),
                                    isFirst: index == 0, isLast: index == ids.count - 1)
                        }
                    }
                }
            }
        }
    }
}

private struct LampRow: View {
    var engine: MusicEngine
    let light: Light
    let online: Bool
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let lamp = engine.settings.lamp(light.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Toggle("Участвует в эффектах", isOn: Binding(
                    get: { lamp.on },
                    set: { new in engine.setLamp(light.id) { $0.on = new } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!light.enabled)
                .help("Участвует ли лампа в эффектах")

                LampSwatch(engine: engine, id: light.id)

                VStack(alignment: .leading, spacing: 2) {
                    Text(light.name).font(.body.weight(.medium))
                    Text(light.model)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !light.enabled {
                    StatusDot(text: L("Выключена в разделе «Свет»"), color: .gray)
                } else if online {
                    StatusDot(text: L("На связи"), color: .green)
                } else {
                    StatusDot(text: L("Не в сети — пропускается"), color: .gray)
                }

                ControlGroup {
                    Button { engine.moveLamp(light.id, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(isFirst)
                        .help("Раньше в порядке")
                        .accessibilityLabel("Передвинуть раньше")
                    Button { engine.moveLamp(light.id, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(isLast)
                        .help("Позже в порядке")
                        .accessibilityLabel("Передвинуть позже")
                }
                .controlGroupStyle(.navigation)
                .fixedSize()
            }

            if lamp.on, light.enabled {
                HStack(alignment: .center, spacing: 18) {
                    Picker("Слушает", selection: Binding(
                        get: { lamp.band },
                        set: { new in engine.setLamp(light.id) { $0.band = new } }
                    )) {
                        ForEach(LampBand.allCases) { band in Text(band.title).tag(band) }
                    }
                    .frame(width: 230)
                    .help("За какой частью звука следит эта лампа")

                    LabeledSlider(title: L("Яркость от"), value: Binding(
                        get: { lamp.floor },
                        set: { new in engine.setLamp(light.id) { $0.floor = new; if $0.ceiling < new { $0.ceiling = new } } }
                    ), range: 0...100, text: "\(Int(lamp.floor.rounded())) %",
                                  help: L("Яркость в тихие моменты"), titleWidth: 74)

                    LabeledSlider(title: L("до"), value: Binding(
                        get: { lamp.ceiling },
                        set: { new in engine.setLamp(light.id) { $0.ceiling = max(1, new); if $0.floor > new { $0.floor = new } } }
                    ), range: 1...100, text: "\(Int(lamp.ceiling.rounded())) %",
                                  help: L("Яркость в самые громкие моменты"), titleWidth: 22)
                }
                .padding(.leading, 50)
            }
        }
        .opacity(light.enabled && (online || !lamp.on) ? 1 : 0.6)
    }
}

/// The color the effect gives a lamp right now.
private struct LampSwatch: View {
    var engine: MusicEngine
    let id: String

    var body: some View {
        let color = engine.lampLook[id]
        Circle()
            .fill(color.map { Color($0) } ?? Color.secondary.opacity(0.15))
            .frame(width: 22, height: 22)
            .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

// MARK: Bar screen

private struct MusicScreenCard: View {
    @Bindable var engine: MusicEngine
    private var screen = ScreenEngine.shared

    init(engine: MusicEngine) { self.engine = engine }

    var body: some View {
        Card(L("Экран бара"), symbol: "rectangle.inset.filled") {
            Toggle("Показывать музыку на экране бара", isOn: $engine.settings.visualizer)
            Picker("Как делить экран со страницами", selection: $engine.settings.visualizerAsPage) {
                Text("Вместо страниц, пока играет музыка").tag(false)
                Text("Отдельной страницей в листании").tag(true)
            }
            .pickerStyle(.radioGroup)
            .disabled(!engine.settings.visualizer)
            if engine.settings.visualizerAsPage {
                HStack {
                    Text("Держать на экране")
                    TextField("", value: $engine.settings.visualizerPageSeconds, format: .number).textFieldStyle(.roundedBorder).frame(width: 50)
                    Text("с")
                    Stepper("", value: $engine.settings.visualizerPageSeconds, in: 5...600, step: 5).labelsHidden()
                }
                .disabled(!engine.settings.visualizer)
                Text("Музыка встаёт в очередь после последней страницы и показывается только пока что-то играет. Остальные страницы идут как обычно.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Пока звучит музыка, рисунок занимает весь экран, а страницы ждут. Через \(Int(MusicEngine.screenIdleAfter)) секунд тишины они возвращаются на то же место. Работает, даже если отправка страниц на бар выключена. Сообщения и таймер BUSY всё равно важнее музыки.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if screen.owner == .guest, !engine.settings.visualizerAsPage {
                Button { screen.dismissGuest() } label: { Label("Вернуть страницы сейчас", systemImage: "rectangle.stack") }
                    .help("Музыка уйдёт с экрана до следующего запуска прослушивания или до паузы в музыке")
            }

            Picker("Рисунок", selection: $engine.settings.visualizerStyle) {
                ForEach(VisualizerStyle.allCases) { style in Text(style.title).tag(style) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 520)

            Text(engine.settings.visualizerStyle.summary)
                .font(.callout)
                .foregroundStyle(.secondary)

            if engine.settings.visualizer, engine.settings.visualizerAsPage, !screen.enabled {
                Label("Отправка страниц на бар сейчас выключена, а музыка стоит в очереди как страница, поэтому на баре её не видно. Включите «Показывать на баре» в разделе «Экран» или выберите «Вместо страниц».",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
