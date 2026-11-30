import Foundation
import Observation

/// Describes one value a data source gives, for the editor's "insert value" menu.
nonisolated struct TokenInfo: Hashable, Sendable, Identifiable {
    var key: String
    var title: String
    var sample: String = ""
    var id: String { key }

    init(_ key: String, _ title: String, _ sample: String = "") {
        self.key = key; self.title = title; self.sample = sample
    }
}

/// A source of live values. Keys it produces all start with `prefix` + ".".
///
/// Two kinds:
/// - instant sources answer `now(params:)` on every frame (time, timer, audio levels);
/// - slow sources answer `fetch(params:)` from time to time (weather, prices) and the hub caches the answer.
@MainActor
protocol DataSource: AnyObject {
    var prefix: String { get }
    var title: String { get }
    var tokens: [TokenInfo] { get }
    /// Seconds between `fetch` calls. Zero for instant sources.
    var interval: TimeInterval { get }
    /// Widget settings that change the answer (for example "city"). Each different set of values is fetched separately.
    var paramKeys: [String] { get }
    func now(params: [String: String]) -> DataContext?
    func fetch(params: [String: String]) async -> DataContext?
    /// Values for previews when there is no real data yet.
    var sample: DataContext { get }
}

extension DataSource {
    var interval: TimeInterval { 0 }
    var paramKeys: [String] { [] }
    func now(params: [String: String]) -> DataContext? { nil }
    func fetch(params: [String: String]) async -> DataContext? { nil }
    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens { ctx.set(t.key, t.sample) }
        return ctx
    }
}

/// Collects values from all data sources and hands each widget the ones it needs.
@Observable
final class DataHub {
    static let shared = DataHub()

    @ObservationIgnored private(set) var sources: [any DataSource] = []
    @ObservationIgnored private var byPrefix: [String: any DataSource] = [:]

    private struct Entry {
        var context: DataContext
        var fetched: Date
        var loading = false
    }
    @ObservationIgnored private var cache: [String: Entry] = [:]

    /// Bumps when slow data arrives, so previews redraw.
    private(set) var revision = 0

    func register(_ source: any DataSource) {
        guard byPrefix[source.prefix] == nil else { return }
        sources.append(source)
        byPrefix[source.prefix] = source
    }

    func source(_ prefix: String) -> (any DataSource)? { byPrefix[prefix] }

    /// Everything the widget needs right now. Slow sources are refreshed in the background when their data is old.
    func context(for widget: WidgetDefinition, params: [String: String] = [:]) -> DataContext {
        var merged = widget.defaultParams
        merged.merge(params) { _, new in new }
        var ctx = DataContext()
        for prefix in widget.sources {
            guard let source = byPrefix[prefix] else { continue }
            if source.interval <= 0 {
                if let now = source.now(params: merged) { ctx.merge(now) }
                continue
            }
            let relevant = source.paramKeys.map { "\($0)=\(merged[$0] ?? "")" }.joined(separator: "&")
            let key = prefix + "?" + relevant
            if let entry = cache[key] {
                ctx.merge(entry.context)
                if !entry.loading, Date().timeIntervalSince(entry.fetched) >= source.interval {
                    refresh(source, key: key, params: merged)
                }
            } else {
                ctx.merge(source.sample)
                cache[key] = Entry(context: source.sample, fetched: .distantPast, loading: true)
                refresh(source, key: key, params: merged, isFirst: true)
            }
        }
        return ctx
    }

    /// Sample values for every registered source: used by the editor when a widget is not on screen.
    var sampleContext: DataContext {
        var ctx = DataContext()
        for source in sources {
            ctx.merge(source.sample)
            if source.interval <= 0, let now = source.now(params: [:]) { ctx.merge(now) }
        }
        return ctx
    }

    /// Sample values only, the same on every run: for contact sheets and tests.
    var sampleOnlyContext: DataContext {
        var ctx = DataContext()
        for source in sources { ctx.merge(source.sample) }
        return ctx
    }

    /// Asks every slow source again on its next use.
    func invalidate(prefix: String? = nil) {
        for key in cache.keys where prefix == nil || key.hasPrefix(prefix! + "?") {
            cache[key]?.fetched = .distantPast
        }
    }

    private func refresh(_ source: any DataSource, key: String, params: [String: String], isFirst: Bool = false) {
        cache[key]?.loading = true
        Task { [weak self] in
            let result = await source.fetch(params: params)
            guard let self else { return }
            if let result {
                self.cache[key] = Entry(context: result, fetched: Date())
            } else {
                // Keep the old values and try again in a while (a quarter of the interval, at least 15 s).
                let retry = max(15, source.interval / 4)
                self.cache[key]?.fetched = Date().addingTimeInterval(retry - source.interval)
                self.cache[key]?.loading = false
            }
            self.revision += 1
        }
    }
}
