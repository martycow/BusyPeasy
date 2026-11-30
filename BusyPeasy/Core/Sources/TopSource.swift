import Foundation

/// The programs that load the processor most, read from `/bin/ps` every 5 seconds (no permission needed).
/// The percent is of one core, as in Activity Monitor, so a busy program can show more than 100.
final class TopSource: DataSource {
    let prefix = "top"
    let title = L("Самые тяжёлые программы")
    let interval: TimeInterval = 5

    let tokens: [TokenInfo] = [
        TokenInfo("top.name", L("Программа, которая грузит процессор сильнее всех"), "Xcode"),
        TokenInfo("top.cpu", L("Её загрузка процессора, % одного ядра"), "87"),
        TokenInfo("top.color", L("Цвет загрузки"), "#FF7A00"),
        TokenInfo("top.name2", L("Вторая программа"), "Safari"),
        TokenInfo("top.cpu2", L("Её загрузка, %"), "31"),
        TokenInfo("top.name3", L("Третья программа"), "WindowServer"),
        TokenInfo("top.cpu3", L("Её загрузка, %"), "12"),
        TokenInfo("top.memName", L("Программа, которая занимает больше всех памяти"), "Safari"),
        TokenInfo("top.mem", L("Её доля памяти, %"), "9"),
        TokenInfo("top.count", L("Сколько процессов запущено"), "612"),
    ]

    func fetch(params: [String: String]) async -> DataContext? {
        guard !Net.isTesting else { return nil }
        let output = await Task.detached(priority: .utility) { () -> String? in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/ps")
            process.arguments = ["-Aceo", "pcpu,pmem,comm"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
        }.value
        return output.flatMap(Self.parse)
    }

    /// Reads `ps -Aceo pcpu,pmem,comm`: a header, then lines like " 12.3  1.4 WindowServer".
    nonisolated static func parse(_ output: String) -> DataContext? {
        var rows: [(cpu: Double, mem: Double, name: String)] = []
        for line in output.split(separator: "\n").dropFirst() {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let cpu = Double(parts[0].replacingOccurrences(of: ",", with: ".")),
                  let mem = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else { continue }
            let name = parts[2].trimmingCharacters(in: .whitespaces)
            // the measuring tool itself is not interesting
            if name == "ps" { continue }
            rows.append((cpu, mem, name))
        }
        guard !rows.isEmpty else { return nil }
        let byCPU = rows.sorted { $0.cpu > $1.cpu }
        var ctx = DataContext()
        for (index, suffix) in ["", "2", "3"].enumerated() {
            let row = index < byCPU.count ? byCPU[index] : (cpu: 0, mem: 0, name: "")
            ctx.set("top.name" + suffix, row.name)
            ctx.set("top.cpu" + suffix, row.cpu)
        }
        ctx.set("top.color", RGBA.ramp(min(1, byCPU[0].cpu / 100)).hex)
        if let heavy = rows.max(by: { $0.mem < $1.mem }) {
            ctx.set("top.memName", heavy.name)
            ctx.set("top.mem", heavy.mem)
        }
        ctx.set("top.count", Double(rows.count))
        return ctx
    }
}
