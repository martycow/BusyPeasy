import SwiftUI
import UniformTypeIdentifiers

/// "Звук и индикатор": the bar's speaker and its status LED.
struct SoundView: View {
    private let library = SoundLibrary.shared
    private let device = DeviceModel.shared
    private let engine = ScreenEngine.shared
    @State private var ledColor = "#FF3B30"
    @State private var name = ""
    @State private var notes = "C5:120 E5:120 G5:120 C6:300"
    @State private var wave = "square"
    @State private var importing = false
    @State private var note: String?

    var body: some View {
        Screen(L("Звук и индикатор"), subtitle: L("Динамик бара играет готовые звуки, ваши мелодии и аудиофайлы; лампочка мигает любым цветом")) {
            Card(L("Громкость бара"), symbol: "speaker.wave.2") {
                HStack {
                    Image(systemName: "speaker").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { Double(device.volume) }, set: { device.setVolume(Int($0)) }), in: 0...100)
                        .frame(maxWidth: 320)
                    Image(systemName: "speaker.wave.3").foregroundStyle(.secondary)
                    Text("\(device.volume)%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    Spacer()
                    Button { library.stop() } label: { Label("Остановить звук", systemImage: "stop.fill") }
                }
                if let error = library.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }

            Card(L("Индикатор"), symbol: "light.beacon.max") {
                HStack(spacing: 10) {
                    HexColorPicker(title: "", hex: $ledColor).labelsHidden()
                    Button { engine.blinkLED(RGBA(hex: ledColor) ?? .white) } label: { Label("Мигнуть", systemImage: "bolt.fill") }
                        .buttonStyle(.borderedProminent)
                    ForEach(["#FF3B30", "#FF9500", "#FFD60A", "#34C759", "#32C8FF", "#0A84FF", "#BF5AF2", "#FFFFFF"], id: \.self) { hex in
                        Button {
                            ledColor = hex
                            engine.blinkLED(RGBA(hex: hex) ?? .white)
                        } label: {
                            Circle().fill(Color(RGBA(hex: hex) ?? .white)).frame(width: 20, height: 20)
                        }.buttonStyle(.plain)
                    }
                }
                Text(engine.enabled
                     ? "Индикатор можно включать и из виджетов (вкладка «Звук и индикатор» в редакторе), и из правил автоматизации."
                     : "Бар принимает цвет индикатора только вместе с картинкой, поэтому на три секунды на экране появится текущая страница.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Card(L("Звуки"), symbol: "music.note.list") {
                ForEach(library.sounds) { sound in
                    HStack {
                        Image(systemName: sound.kind == .stock ? "shippingbox" : (sound.kind == .melody ? "pianokeys" : "waveform"))
                            .foregroundStyle(.secondary).frame(width: 20)
                        Text(sound.name)
                        if sound.kind == .melody {
                            Text(sound.source).font(.caption.monospaced()).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        Spacer()
                        if sound.kind != .stock {
                            Button { library.preview(sound) } label: { Image(systemName: "headphones") }
                                .buttonStyle(.borderless).help("Послушать на Mac")
                        }
                        Button { library.play(sound.id) } label: { Label("На баре", systemImage: "play.fill") }
                            .controlSize(.small)
                        if !sound.builtin {
                            Button { library.delete(sound.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            Card(L("Своя мелодия"), symbol: "pianokeys") {
                TextField("Ноты", text: $notes, axis: .vertical).textFieldStyle(.roundedBorder).font(.body.monospaced()).lineLimit(1...4)
                Text("Ноты через пробел: буква A–G, при необходимости # или b, октава 0–8, после двоеточия длительность в миллисекундах. «-» — пауза. Пример: C5:120 -:60 E5:240")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Picker("Тембр", selection: $wave) {
                        Text("Меандр (8 бит)").tag("square")
                        Text("Синус (мягкий)").tag("sine")
                        Text("Треугольник").tag("triangle")
                        Text("Пила (резкий)").tag("saw")
                    }.frame(maxWidth: 260)
                    TextField("Название", text: $name).textFieldStyle(.roundedBorder).frame(maxWidth: 200)
                    Spacer()
                    Button { library.preview(BarSound(id: "_draft", name: "", kind: .melody, source: notes, wave: wave)) } label: { Label("Послушать", systemImage: "headphones") }
                    Button("Сохранить") {
                        let title = name.trimmingCharacters(in: .whitespaces)
                        let saved = library.addMelody(name: title.isEmpty ? String(localized: "Мелодия \(library.sounds.filter { !$0.builtin }.count + 1)") : title, notes: notes, wave: wave)
                        note = String(localized: "Мелодия «\(saved.name)» сохранена.")
                        name = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(notes.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Card(L("Звук из файла"), symbol: "waveform.badge.plus") {
                HStack {
                    Button { importing = true } label: { Label("Выбрать аудиофайл…", systemImage: "folder") }
                    Text("Любой формат, который читает macOS. Берутся первые 20 секунд, звук становится моно.").font(.caption).foregroundStyle(.secondary)
                }
                if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let sound = try library.addFile(url)
                note = String(localized: "Звук «\(sound.name)» добавлен. При первом проигрывании он загрузится на бар.")
            } catch {
                note = String(localized: "Не получилось прочитать файл: \(error.localizedDescription)")
            }
        }
    }
}
