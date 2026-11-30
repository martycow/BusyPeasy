import Darwin
import Foundation
import IOKit.ps

/// This Mac: processor, memory, disk, battery, network speed, uptime.
final class SystemSource: DataSource {
    let prefix = "sys"
    let title = L("Этот Mac")

    let tokens: [TokenInfo] = [
        TokenInfo("sys.cpu", L("Загрузка процессора, %"), "23"),
        TokenInfo("sys.mem", L("Занятая память, %"), "61"),
        TokenInfo("sys.memUsed", L("Занятая память, ГБ"), "19.4"),
        TokenInfo("sys.memTotal", L("Вся память, ГБ"), "32"),
        TokenInfo("sys.disk", L("Занятое место на диске, %"), "72"),
        TokenInfo("sys.diskFree", L("Свободно на диске, ГБ"), "268"),
        TokenInfo("sys.battery", L("Заряд батареи Mac, %"), "84"),
        TokenInfo("sys.charging", L("1, если Mac заряжается"), "0"),
        TokenInfo("sys.hasBattery", L("1, если у Mac есть батарея"), "1"),
        TokenInfo("sys.down", L("Скорость загрузки (с единицей)"), "1.2M"),
        TokenInfo("sys.up", L("Скорость отдачи (с единицей)"), "84K"),
        TokenInfo("sys.downKB", L("Скорость загрузки, КБ/с"), "1240"),
        TokenInfo("sys.upKB", L("Скорость отдачи, КБ/с"), "84"),
        TokenInfo("sys.uptime", L("Время работы Mac"), L("3д 4ч")),
        TokenInfo("sys.load", L("Средняя нагрузка за минуту"), "2.31"),
        TokenInfo("sys.thermal", L("Нагрев: норма, тепло, горячо, перегрев"), L("норма")),
        TokenInfo("sys.host", L("Имя компьютера"), "MacBook"),
        TokenInfo("sys.ip", L("Адрес Mac в локальной сети"), "10.0.0.5"),
        TokenInfo("sys.cpu.history", L("История загрузки процессора (для графика)"), ""),
        TokenInfo("sys.mem.history", L("История памяти (для графика)"), ""),
        TokenInfo("sys.down.history", L("История скорости загрузки (для графика)"), ""),
    ]

    private var lastSample = Date.distantPast
    private var current = DataContext()
    private var cpuTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var netBytes: (rx: UInt64, tx: UInt64, at: Date)?
    private var cpuHistory: [Double] = []
    private var memHistory: [Double] = []
    private var downHistory: [Double] = []

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["sys.cpu.history"] = (0..<72).map { 30 + 25 * sin(Double($0) / 5) + Double(($0 * 37) % 17) }
        ctx.series["sys.mem.history"] = (0..<72).map { 55 + 8 * sin(Double($0) / 9) }
        ctx.series["sys.down.history"] = (0..<72).map { 400 + 380 * sin(Double($0) / 4) }
        return ctx
    }

    /// Instant source, but the measurements themselves are taken once a second.
    func now(params: [String: String]) -> DataContext? {
        if Date().timeIntervalSince(lastSample) >= 1 {
            lastSample = Date()
            current = measure()
        }
        return current
    }

    private func measure() -> DataContext {
        var ctx = DataContext()

        // CPU
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if result == KERN_SUCCESS {
            let ticks = (user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1), idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
            if let last = cpuTicks {
                let busy = Double((ticks.user &- last.user) + (ticks.system &- last.system) + (ticks.nice &- last.nice))
                let total = busy + Double(ticks.idle &- last.idle)
                if total > 0 { ctx.set("sys.cpu", busy / total * 100) }
            }
            cpuTicks = ticks
        }
        if ctx.numbers["sys.cpu"] == nil { ctx.set("sys.cpu", current.numbers["sys.cpu"] ?? 0) }

        // Memory
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let vmResult = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount) }
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        if vmResult == KERN_SUCCESS, total > 0 {
            var pageSize: vm_size_t = 0
            host_page_size(mach_host_self(), &pageSize)
            let page = Double(pageSize)
            let used = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
            ctx.set("sys.mem", used / total * 100)
            ctx.set("sys.memUsed", used / 1_073_741_824, digits: 1)
        }
        ctx.set("sys.memTotal", total / 1_073_741_824)

        // Disk
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeTotalCapacity, let free = values.volumeAvailableCapacityForImportantUsage, capacity > 0 {
            ctx.set("sys.disk", (1 - Double(free) / Double(capacity)) * 100)
            ctx.set("sys.diskFree", Double(free) / 1_000_000_000)
        }

        // Battery
        var hasBattery = false
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for item in list {
                guard let d = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                hasBattery = true
                let cur = d[kIOPSCurrentCapacityKey] as? Double ?? 0
                let cap = d[kIOPSMaxCapacityKey] as? Double ?? 100
                ctx.set("sys.battery", cap > 0 ? cur / cap * 100 : 0)
                ctx.set("sys.charging", (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue ? "1" : "0")
            }
        }
        ctx.set("sys.hasBattery", hasBattery ? "1" : "0")
        if !hasBattery {
            ctx.set("sys.battery", 100)
            ctx.set("sys.charging", "1")
        }

        // Network
        let (rx, tx, ip) = Self.networkCounters()
        let nowDate = Date()
        if let last = netBytes {
            let dt = nowDate.timeIntervalSince(last.at)
            if dt > 0 {
                let down = Double(rx &- last.rx) / dt / 1024
                let up = Double(tx &- last.tx) / dt / 1024
                ctx.set("sys.downKB", max(0, down))
                ctx.set("sys.upKB", max(0, up))
                ctx.set("sys.down", Self.speed(max(0, down)))
                ctx.set("sys.up", Self.speed(max(0, up)))
            }
        } else {
            ctx.set("sys.downKB", 0); ctx.set("sys.upKB", 0)
            ctx.set("sys.down", "0K"); ctx.set("sys.up", "0K")
        }
        netBytes = (rx, tx, nowDate)
        ctx.set("sys.ip", ip)

        // Uptime, load, heat
        let up = ProcessInfo.processInfo.systemUptime
        let days = Int(up) / 86400, hours = Int(up) % 86400 / 3600, minutes = Int(up) % 3600 / 60
        ctx.set("sys.uptime", days > 0 ? String(localized: "\(days)д \(hours)ч") : String(localized: "\(hours)ч \(minutes)м"))
        var loads = [Double](repeating: 0, count: 3)
        getloadavg(&loads, 3)
        ctx.set("sys.load", loads[0], digits: 2)
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = L("норма")
        case .fair: thermal = L("тепло")
        case .serious: thermal = L("горячо")
        case .critical: thermal = L("перегрев")
        @unknown default: thermal = "?"
        }
        ctx.set("sys.thermal", thermal)
        ctx.numbers["sys.thermalLevel"] = Double(ProcessInfo.processInfo.thermalState.rawValue)
        ctx.set("sys.host", Host.current().localizedName ?? "Mac")

        func push(_ history: inout [Double], _ v: Double) {
            history.append(v)
            if history.count > 72 { history.removeFirst(history.count - 72) }
        }
        push(&cpuHistory, ctx.numbers["sys.cpu"] ?? 0)
        push(&memHistory, ctx.numbers["sys.mem"] ?? 0)
        push(&downHistory, ctx.numbers["sys.downKB"] ?? 0)
        ctx.series["sys.cpu.history"] = cpuHistory
        ctx.series["sys.mem.history"] = memHistory
        ctx.series["sys.down.history"] = downHistory
        return ctx
    }

    private static func speed(_ kb: Double) -> String {
        if kb >= 1024 * 1024 { return String(format: "%.1fG", kb / 1024 / 1024) }
        if kb >= 1000 { return String(format: "%.1fM", kb / 1024) }
        return "\(Int(kb))K"
    }

    /// Bytes received and sent on real interfaces, and the first local IPv4 address.
    private static func networkCounters() -> (UInt64, UInt64, String) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return (0, 0, "") }
        defer { freeifaddrs(head) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ip = ""
        var next = head
        while let item = next {
            next = item.pointee.ifa_next
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en"), let addr = item.pointee.ifa_addr else { continue }
            if addr.pointee.sa_family == UInt8(AF_LINK), let data = item.pointee.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(d.ifi_ibytes)
                tx += UInt64(d.ifi_obytes)
            } else if addr.pointee.sa_family == UInt8(AF_INET), ip.isEmpty {
                let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                let text = String(cString: inet_ntoa(sin.sin_addr))
                if !text.hasPrefix("169.254"), !text.hasPrefix("10.0.4.") { ip = text }
            }
        }
        return (rx, tx, ip)
    }
}
