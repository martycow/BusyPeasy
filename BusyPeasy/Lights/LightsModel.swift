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

/// Several lamps the user controls as one: a floor lamp with two bulbs, "desk", "everything behind the monitor".
/// A lamp can be in any number of groups.
nonisolated struct LightGroup: Codable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var lightIDs: [String]
}

/// The list of lamps, their current state, groups and saved scenes. All lamp commands in the app go through here.
@Observable
final class LightsModel {
    static let shared = LightsModel()

    private(set) var lights: [Light] = []
    private(set) var states: [String: LightState] = [:]
    /// Ids of lamps that answered the last state request.
    private(set) var online: Set<String> = []
    private(set) var scenes: [LightScene] = []
    private(set) var groups: [LightGroup] = []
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
        groups = Storage.load([LightGroup].self, from: "light-groups.json") ?? []
        // Lamps found while the app was in Russian got Russian default names ("Лампочка 2"). In another language
        // those defaults are translated; names the user typed are not in the table and stay as they are.
        if !Loc.isRussian {
            var renamed = false
            for i in lights.indices {
                let parts = lights[i].name.split(separator: " ")
                let numbered = parts.count > 1 && Int(parts[parts.count - 1]) != nil
                let base = numbered ? parts.dropLast().joined(separator: " ") : lights[i].name
                let translated = Loc.preset(base)
                if translated != base {
                    lights[i].name = numbered ? "\(translated) \(parts[parts.count - 1])" : translated
                    renamed = true
                }
            }
            if renamed { Storage.save(lights, to: "lights.json") }
        }
        // Rooms of the first version become groups.
        let rooms = Self.distinct(lights.map(\.room).filter { !$0.isEmpty })
        if !rooms.isEmpty {
            for room in rooms where !groups.contains(where: { $0.name == room }) {
                groups.append(LightGroup(name: room, lightIDs: lights.filter { $0.room == room }.map(\.id)))
            }
            for i in lights.indices { lights[i].room = "" }
            persist()
            persistGroups()
        }
    }

    private static func distinct(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    func driver(for light: Light) -> (any LightDriver)? { drivers.first { $0.id == light.driver } }

    var activeLights: [Light] { lights.filter(\.enabled) }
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
                // write only real changes: every write redraws the lists, and a redraw closes an open menu
                if pending[light.id] == nil, !effectRunning, states[light.id] != state { states[light.id] = state }
            }
        }
        if seen != online { online = seen }
    }

    // MARK: Editing the list

    func rename(_ id: String, to name: String) { update(id) { $0.name = name } }
    func setEnabled(_ id: String, _ enabled: Bool) { update(id) { $0.enabled = enabled } }

    func forget(_ id: String) {
        lights.removeAll { $0.id == id }
        states[id] = nil
        persist()
        for i in groups.indices { groups[i].lightIDs.removeAll { $0 == id } }
        persistGroups()
    }

    /// Puts a lamp right before another one in the list, or at the end when `target` is nil.
    func move(_ id: String, before target: String?) {
        guard id != target, let from = lights.firstIndex(where: { $0.id == id }) else { return }
        let lamp = lights.remove(at: from)
        if let target, let to = lights.firstIndex(where: { $0.id == target }) {
            lights.insert(lamp, at: to)
        } else {
            lights.append(lamp)
        }
        persist()
    }

    /// Moves a lamp one place up (-1) or down (+1).
    func shift(_ id: String, by offset: Int) {
        guard let i = lights.firstIndex(where: { $0.id == id }), lights.indices.contains(i + offset) else { return }
        lights.swapAt(i, i + offset)
        persist()
    }

    // MARK: Groups

    func group(_ id: String) -> LightGroup? { groups.first { $0.id == id } }

    /// Lamps of a group, in the order of the lamp list.
    func lights(in group: LightGroup) -> [Light] { lights.filter { group.lightIDs.contains($0.id) } }

    func groups(of lightID: String) -> [LightGroup] { groups.filter { $0.lightIDs.contains(lightID) } }

    @discardableResult
    func addGroup(name: String, lightIDs: [String]) -> LightGroup {
        let cleaned = name.trimmingCharacters(in: .whitespaces)
        let group = LightGroup(name: cleaned.isEmpty ? String(localized: "Группа \(groups.count + 1)") : cleaned, lightIDs: lightIDs)
        groups.append(group)
        persistGroups()
        return group
    }

    func updateGroup(_ group: LightGroup) {
        guard let i = groups.firstIndex(where: { $0.id == group.id }) else { return }
        groups[i] = group
        persistGroups()
    }

    func deleteGroup(_ id: String) {
        groups.removeAll { $0.id == id }
        persistGroups()
    }

    func shiftGroup(_ id: String, by offset: Int) {
        guard let i = groups.firstIndex(where: { $0.id == id }), groups.indices.contains(i + offset) else { return }
        groups.swapAt(i, i + offset)
        persistGroups()
    }

    /// Adds the lamp to the group or takes it out.
    func setMembership(_ lightID: String, in groupID: String, _ member: Bool) {
        guard let i = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[i].lightIDs.removeAll { $0 == lightID }
        if member { groups[i].lightIDs.append(lightID) }
        persistGroups()
    }

    /// One command for every lamp of the group.
    func set(_ change: LightChange, group id: String) {
        guard let group = group(id) else { return }
        for light in lights(in: group) { set(change, for: light.id) }
    }

    /// What a group shows as a whole: on when any lamp is on, the average brightness, the first lit lamp's color.
    func state(of group: LightGroup) -> LightState {
        let members = lights(in: group).compactMap { states[$0.id] }
        let lit = members.filter(\.on)
        guard let first = lit.first ?? members.first else { return LightState(on: false) }
        var out = first
        out.on = !lit.isEmpty
        let source = lit.isEmpty ? members : lit
        out.brightness = source.reduce(0) { $0 + $1.brightness } / max(1, source.count)
        return out
    }

    private func persistGroups() { Storage.save(groups, to: "light-groups.json") }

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

    func setAll(_ change: LightChange) {
        for light in activeLights { set(change, for: light.id) }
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
    let title = L("Свет")

    let tokens: [TokenInfo] = [
        TokenInfo("lights.on", L("Сколько ламп включено"), "3"),
        TokenInfo("lights.total", L("Сколько ламп всего"), "6"),
        TokenInfo("lights.anyOn", L("1, если горит хотя бы одна"), "1"),
        TokenInfo("lights.color", L("Цвет первой включённой лампы"), "#FFB000"),
        TokenInfo("lights.brightness", L("Средняя яркость включённых ламп, %"), "80"),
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
