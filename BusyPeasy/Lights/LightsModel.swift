import Foundation
import Observation

/// A saved look of the room: what each lamp should show.
nonisolated struct LightScene: Codable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var symbol: String = "lightbulb.2"
    /// Lamp id → state. Lamps that are not listed are left alone.
    var states: [String: LightState]
}

/// The list of lamps, their current state, and saved scenes. All lamp commands in the app go through here.
@Observable
final class LightsModel {
    static let shared = LightsModel()

    private(set) var lights: [Light] = []
    private(set) var states: [String: LightState] = [:]
    /// Ids of lamps that answered the last state request.
    private(set) var online: Set<String> = []
    private(set) var scenes: [LightScene] = []
    private(set) var scanning = false
    private(set) var lastError: String?

    /// While an effect (music sync) drives the lamps, regular polling must not fight it.
    @ObservationIgnored var effectRunning = false

    @ObservationIgnored let drivers: [any LightDriver] = [GoveeDriver()]
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pending: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var saved: [String: LightState]?

    private init() {
        lights = Storage.load([Light].self, from: "lights.json") ?? []
        scenes = Storage.load([LightScene].self, from: "light-scenes.json") ?? []
    }

    func driver(for light: Light) -> (any LightDriver)? { drivers.first { $0.id == light.driver } }

    var activeLights: [Light] { lights.filter(\.enabled) }
    var rooms: [String] {
        var seen = Set<String>()
        return lights.map(\.room).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    var anyOn: Bool { activeLights.contains { states[$0.id]?.on == true } }
    var onCount: Int { activeLights.filter { states[$0.id]?.on == true }.count }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            await self?.scan()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard let self else { return }
                if !self.effectRunning { await self.refreshStates() }
            }
        }
    }

    /// Looks for lamps and merges them with the known ones (names and rooms the user gave are kept).
    func scan() async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        var merged = lights
        var failure: String?
        for driver in drivers {
            do {
                for found in try await driver.discover() {
                    if let i = merged.firstIndex(where: { $0.id == found.id }) {
                        merged[i].address = found.address
                        merged[i].model = found.model
                    } else {
                        var new = found
                        // number lamps of the same model: "Лампочка 2"
                        let same = merged.filter { $0.model == found.model }.count
                        if same > 0 { new.name += " \(same + 1)" }
                        merged.append(new)
                    }
                }
            } catch {
                failure = error.localizedDescription
            }
        }
        lastError = failure
        if merged != lights {
            lights = merged
            persist()
        }
        await refreshStates()
    }

    func refreshStates() async {
        var seen = Set<String>()
        for light in lights {
            guard let driver = driver(for: light) else { continue }
            if let state = await driver.state(of: light) {
                seen.insert(light.id)
                // do not overwrite a value the user is dragging right now
                if pending[light.id] == nil, !effectRunning { states[light.id] = state }
            }
        }
        if seen != online { online = seen }
    }

    // MARK: Editing the list

    func rename(_ id: String, to name: String) { update(id) { $0.name = name } }
    func setRoom(_ id: String, _ room: String) { update(id) { $0.room = room } }
    func setEnabled(_ id: String, _ enabled: Bool) { update(id) { $0.enabled = enabled } }

    func forget(_ id: String) {
        lights.removeAll { $0.id == id }
        states[id] = nil
        persist()
    }

    private func update(_ id: String, _ change: (inout Light) -> Void) {
        guard let i = lights.firstIndex(where: { $0.id == id }) else { return }
        change(&lights[i])
        persist()
    }

    private func persist() { Storage.save(lights, to: "lights.json") }

    // MARK: Control

    func set(_ change: LightChange, for id: String) {
        guard let light = lights.first(where: { $0.id == id }), let driver = driver(for: light) else { return }
        var state = states[id] ?? LightState()
        switch change {
        case .power(let on): state.on = on
        case .brightness(let v): state.brightness = max(1, min(100, v))
        case .color(let c): state.color = c; state.kelvin = 0; state.on = true
        case .kelvin(let k): state.kelvin = k; state.on = true
        }
        states[id] = state
        // Sliders fire many times a second; send the newest value, at most every 80 ms per lamp.
        pending[id]?.cancel()
        pending[id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            do {
                try await driver.apply(change, to: light)
                self?.lastError = nil
            } catch {
                self?.lastError = error.localizedDescription
            }
            self?.pending[id] = nil
        }
    }

    func setAll(_ change: LightChange, room: String? = nil) {
        for light in activeLights where room == nil || light.room == room {
            set(change, for: light.id)
        }
    }

    func toggle(_ id: String) {
        set(.power(!(states[id]?.on ?? false)), for: id)
    }

    /// Sends a whole state to a lamp at once, without the slider delay.
    func apply(_ state: LightState, to id: String) async {
        guard let light = lights.first(where: { $0.id == id }), let driver = driver(for: light) else { return }
        states[id] = state
        do {
            if state.on {
                try await driver.apply(.power(true), to: light)
                try await driver.apply(state.kelvin > 0 ? .kelvin(state.kelvin) : .color(state.color), to: light)
                try await driver.apply(.brightness(state.brightness), to: light)
            } else {
                try await driver.apply(.power(false), to: light)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Scenes

    /// Saves what the lamps show now as a scene.
    @discardableResult
    func captureScene(name: String, lightIDs: [String]? = nil) -> LightScene {
        let ids = lightIDs ?? activeLights.map(\.id)
        var picked: [String: LightState] = [:]
        for id in ids { if let s = states[id] { picked[id] = s } }
        let scene = LightScene(name: name, states: picked)
        scenes.append(scene)
        Storage.save(scenes, to: "light-scenes.json")
        return scene
    }

    func saveScene(_ scene: LightScene) {
        if let i = scenes.firstIndex(where: { $0.id == scene.id }) { scenes[i] = scene } else { scenes.append(scene) }
        Storage.save(scenes, to: "light-scenes.json")
    }

    func deleteScene(_ id: String) {
        scenes.removeAll { $0.id == id }
        Storage.save(scenes, to: "light-scenes.json")
    }

    func apply(scene id: String) {
        guard let scene = scenes.first(where: { $0.id == id }) else { return }
        Task {
            for (lightID, state) in scene.states { await apply(state, to: lightID) }
        }
    }

    /// Remembers the current look so `restore()` can bring it back (used by music sync and by "busy" rules).
    func remember() {
        var snapshot: [String: LightState] = [:]
        for light in activeLights { if let s = states[light.id] { snapshot[light.id] = s } }
        saved = snapshot
    }

    func restore() {
        guard let snapshot = saved else { return }
        saved = nil
        Task {
            for (id, state) in snapshot { await apply(state, to: id) }
        }
    }

    var hasRemembered: Bool { saved != nil }
}

/// Lamp values for widgets.
final class LightsSource: DataSource {
    let prefix = "lights"
    let title = "Свет"

    let tokens: [TokenInfo] = [
        TokenInfo("lights.on", "Сколько ламп включено", "3"),
        TokenInfo("lights.total", "Сколько ламп всего", "6"),
        TokenInfo("lights.anyOn", "1, если горит хотя бы одна", "1"),
        TokenInfo("lights.color", "Цвет первой включённой лампы", "#FFB000"),
        TokenInfo("lights.brightness", "Средняя яркость включённых ламп, %", "80"),
    ]

    func now(params: [String: String]) -> DataContext? {
        let model = LightsModel.shared
        var ctx = DataContext()
        let lit = model.activeLights.compactMap { light in model.states[light.id].flatMap { $0.on ? $0 : nil } }
        ctx.set("lights.on", Double(lit.count))
        ctx.set("lights.total", Double(model.activeLights.count))
        ctx.set("lights.anyOn", lit.isEmpty ? "0" : "1")
        ctx.set("lights.color", lit.first.map { $0.kelvin > 0 ? "#FFD9A0" : $0.color.hex } ?? "#46464B")
        ctx.set("lights.brightness", lit.isEmpty ? 0 : Double(lit.reduce(0) { $0 + $1.brightness }) / Double(lit.count))
        return ctx
    }
}
