import Foundation

/// Live values a widget can show: text by key, numbers by key, and short histories for charts.
nonisolated struct DataContext: Sendable, Equatable {
    var values: [String: String] = [:]
    var numbers: [String: Double] = [:]
    var series: [String: [Double]] = [:]

    init() {}

    mutating func set(_ key: String, _ text: String) { values[key] = text }

    /// Stores a number and its default text form.
    mutating func set(_ key: String, _ number: Double, digits: Int = 0) {
        numbers[key] = number
        values[key] = digits == 0 ? String(Int(number.rounded())) : String(format: "%.\(digits)f", number)
    }

    mutating func merge(_ other: DataContext) {
        values.merge(other.values) { _, new in new }
        numbers.merge(other.numbers) { _, new in new }
        series.merge(other.series) { _, new in new }
    }

    func text(_ key: String) -> String? { values[key] }

    func number(_ key: String) -> Double? {
        if let n = numbers[key] { return n }
        if let s = values[key] { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
}

/// `{{key}}` and `{{key|filter:arg}}` substitution, plus tiny comparisons for "show only when".
///
/// Filters: `upper`, `lower`, `cap`, `pad:2`, `fixed:1`, `int`, `trunc:8`, `default:--`,
/// `ramp` (0…100 → green…red color), `ramp:inv` (0…100 → red…green), `pct` (0…1 → 0…100), `abs`, `sign`.
nonisolated enum Template {
    /// Keys used in a template, without filters. `param.` keys are left out.
    static func keys(in template: String) -> [String] {
        var out: [String] = []
        scan(template) { key, _ in
            if !key.hasPrefix("param.") { out.append(key) }
            return ""
        }
        return out
    }

    static func render(_ template: String, _ ctx: DataContext, params: [String: String] = [:]) -> String {
        guard template.contains("{{") else { return template }
        return scan(template) { key, filters in
            var value: String
            var number: Double?
            if key.hasPrefix("param.") {
                value = params[String(key.dropFirst(6))] ?? ""
                number = Double(value)
            } else {
                value = ctx.values[key] ?? ""
                number = ctx.number(key)
            }
            for filter in filters {
                (value, number) = apply(filter, value, number)
            }
            return value
        }
    }

    /// A number from a template or a plain literal: "0.5", "{{cpu.percent}}".
    static func number(_ template: String, _ ctx: DataContext, params: [String: String] = [:]) -> Double? {
        let t = template.trimmingCharacters(in: .whitespaces)
        if let direct = Double(t) { return direct }
        if t.hasPrefix("{{"), t.hasSuffix("}}"), !t.dropFirst(2).dropLast(2).contains("{{") {
            let inner = String(t.dropFirst(2).dropLast(2))
            let parts = inner.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 1, let key = parts.first {
                if key.hasPrefix("param.") { return Double(params[String(key.dropFirst(6))] ?? "") }
                return ctx.number(key)
            }
        }
        return Double(render(t, ctx, params: params).replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    /// "a < b", "a >= b", "a == b", "a != b", or a single value (true when not empty, not "0", not "false").
    static func condition(_ expression: String, _ ctx: DataContext, params: [String: String] = [:]) -> Bool {
        let e = expression.trimmingCharacters(in: .whitespaces)
        if e.isEmpty { return true }
        if e.contains("&&") {
            return e.components(separatedBy: "&&").allSatisfy { condition($0, ctx, params: params) }
        }
        if e.contains("||") {
            return e.components(separatedBy: "||").contains { condition($0, ctx, params: params) }
        }
        for op in ["<=", ">=", "==", "!=", "<", ">"] {
            // look for the operator outside of {{ }}
            guard let range = operatorRange(op, in: e) else { continue }
            let lhs = render(String(e[..<range.lowerBound]), ctx, params: params).trimmingCharacters(in: .whitespaces)
            let rhs = render(String(e[range.upperBound...]), ctx, params: params).trimmingCharacters(in: .whitespaces)
            if let a = Double(lhs), let b = Double(rhs) {
                switch op {
                case "<=": return a <= b
                case ">=": return a >= b
                case "==": return a == b
                case "!=": return a != b
                case "<": return a < b
                default: return a > b
                }
            }
            switch op {
            case "==": return lhs == rhs
            case "!=": return lhs != rhs
            default: return false
            }
        }
        let v = render(e, ctx, params: params).trimmingCharacters(in: .whitespaces).lowercased()
        return !(v.isEmpty || v == "0" || v == "false" || v == "no" || v == "off")
    }

    private static func operatorRange(_ op: String, in text: String) -> Range<String.Index>? {
        var depth = 0
        var i = text.startIndex
        while i < text.endIndex {
            if text[i...].hasPrefix("{{") { depth += 1; i = text.index(i, offsetBy: 2); continue }
            if text[i...].hasPrefix("}}") { depth = max(0, depth - 1); i = text.index(i, offsetBy: 2); continue }
            if depth == 0, text[i...].hasPrefix(op) {
                // "<" must not match the start of "<="
                let end = text.index(i, offsetBy: op.count)
                if op.count == 1, end < text.endIndex, text[end] == "=" { i = text.index(after: i); continue }
                return i..<end
            }
            i = text.index(after: i)
        }
        return nil
    }

    @discardableResult
    private static func scan(_ template: String, _ replace: (String, [String]) -> String) -> String {
        var out = ""
        var rest = Substring(template)
        while let open = rest.range(of: "{{") {
            out += rest[..<open.lowerBound]
            guard let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) else {
                out += rest[open.lowerBound...]
                return out
            }
            let parts = rest[open.upperBound..<close.lowerBound].split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            if let key = parts.first {
                out += replace(key, Array(parts.dropFirst()))
            }
            rest = rest[close.upperBound...]
        }
        out += rest
        return out
    }

    private static func apply(_ filter: String, _ value: String, _ number: Double?) -> (String, Double?) {
        let pieces = filter.split(separator: ":", maxSplits: 1).map(String.init)
        let name = pieces.first ?? ""
        let arg = pieces.count > 1 ? pieces[1] : ""
        switch name {
        case "upper": return (value.uppercased(), number)
        case "lower": return (value.lowercased(), number)
        case "cap": return (value.prefix(1).uppercased() + value.dropFirst(), number)
        case "pad":
            let n = Int(arg) ?? 2
            return (String(repeating: "0", count: max(0, n - value.count)) + value, number)
        case "lpad":
            let n = Int(arg) ?? 2
            return (String(repeating: " ", count: max(0, n - value.count)) + value, number)
        case "fixed":
            guard let number else { return (value, number) }
            return (String(format: "%.\(Int(arg) ?? 1)f", number), number)
        case "int":
            guard let number else { return (value, number) }
            return (String(Int(number.rounded())), number.rounded())
        case "abs":
            guard let number else { return (value, number) }
            let a = abs(number)
            return (a == a.rounded() ? String(Int(a)) : String(format: "%.1f", a), a)
        case "sign":
            guard let number else { return (value, number) }
            return ((number > 0 ? "+" : "") + value, number)
        case "pct":
            guard let number else { return (value, number) }
            return (String(Int((number * 100).rounded())), number * 100)
        case "trunc":
            let n = Int(arg) ?? 8
            return (value.count > n ? String(value.prefix(n)) : value, number)
        case "default":
            return (value.isEmpty ? arg : value, number)
        case "ramp":
            guard let number else { return ("#FFFFFF", nil) }
            let t = max(0, min(1, number / 100))
            return (RGBA.ramp(arg == "inv" ? 1 - t : t).hex, number)
        default:
            return (value, number)
        }
    }
}
