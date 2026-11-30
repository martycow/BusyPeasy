import Foundation

/// Counts how often the big screens are rebuilt, to catch a screen that redraws on every frame of an animation
/// (which closes its open menus). Off unless BUSYPEASY_COUNT_RENDERS is set; `./build.sh shots` prints the counts.
enum RenderCounter {
    static let enabled = ProcessInfo.processInfo.environment["BUSYPEASY_COUNT_RENDERS"] != nil
    private static var counts: [String: Int] = [:]

    static func hit(_ name: String) {
        guard enabled else { return }
        counts[name, default: 0] += 1
    }

    static func reset() { counts = [:] }

    static var summary: String {
        counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }
}
