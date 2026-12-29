import Darwin
import Foundation
import IOKit

struct AppUsage: Identifiable {
    let name: String
    let percent: Double
    var id: String { name }
}

struct Usage {
    /// Average of all cores, 0-100.
    var cpu = 0.0
    var gpu = 0.0
    /// CPU percent as in Activity Monitor: 100 = one core.
    var topCPU: [AppUsage] = []
    var topGPU: [AppUsage] = []
}

/// Values come from the difference between two reads; runs in the background so the UI doesn't stall.
actor UsageReader {
    private var ticks: (busy: Double, total: Double)?
    private var gpuTimes: [Int32: Double] = [:]
    private var gpuDate: Date?

    func read() -> Usage {
        var usage = Usage()
        usage.cpu = cpuLoad()
        usage.gpu = gpuLoad()
        usage.topCPU = topCPU()
        usage.topGPU = topGPU()
        return usage
    }

    /// Cheap read without the process list.
    func totals() -> (cpu: Double, gpu: Double) { (cpuLoad(), gpuLoad()) }

    private func cpuLoad() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        // Order: user, system, idle, nice
        let t = info.cpu_ticks
        let now = (busy: Double(t.0) + Double(t.1) + Double(t.3), total: Double(t.0) + Double(t.1) + Double(t.2) + Double(t.3))
        defer { ticks = now }
        guard let old = ticks, now.total > old.total else { return 0 }
        return (now.busy - old.busy) / (now.total - old.total) * 100
    }

    private func accelerators(_ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return }
        each(iterator, body)
    }

    private func each(_ iterator: io_iterator_t, _ body: (io_registry_entry_t) -> Void) {
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    private func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private func gpuLoad() -> Double {
        var load = 0.0
        accelerators {
            let stats = property($0, "PerformanceStatistics") as? [String: Any]
            load = max(load, (stats?["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0)
        }
        return load
    }

    /// Each Metal connection counts its own GPU time (ns).
    private func topGPU() -> [AppUsage] {
        var times: [Int32: Double] = [:]
        accelerators { accelerator in
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &children) == KERN_SUCCESS else { return }
            each(children) { client in
                // "pid 408, WindowServer"
                guard let creator = property(client, "IOUserClientCreator") as? String,
                      let pid = Int32(creator.dropFirst(4).prefix { $0.isNumber }),
                      let usage = property(client, "AppUsage") as? [[String: Any]] else { return }
                times[pid, default: 0] += usage.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) }
            }
        }
        let now = Date()
        let elapsed = gpuDate.map { now.timeIntervalSince($0) } ?? 0
        let old = gpuTimes
        gpuTimes = times
        gpuDate = now
        // An old sample is meaningless if the panel was closed for long.
        guard elapsed > 0.2, elapsed < 10 else { return [] }
        // Idle apps are listed too so there are always three; ties use total GPU time so the order doesn't jump.
        var apps: [String: (percent: Double, time: Double)] = [:]
        for (pid, time) in times {
            guard let before = old[pid], time > 0 else { continue }
            let name = appName(pid)
            apps[name, default: (0, 0)].percent += min(max(time - before, 0) / (elapsed * 1e9) * 100, 100)
            apps[name, default: (0, 0)].time += time
        }
        return apps.sorted { ($0.value.percent.rounded(), $0.value.time) > ($1.value.percent.rounded(), $1.value.time) }
            .prefix(3).map { AppUsage(name: $0.key, percent: $0.value.percent) }
    }

    /// `ps` also shows root processes (such as WindowServer).
    private func topCPU() -> [AppUsage] {
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-Axo", "pid=,pcpu="]
        ps.environment = ["LC_ALL": "C"] // use a dot as decimal separator
        let pipe = Pipe()
        ps.standardOutput = pipe
        guard (try? ps.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        ps.waitUntilExit()
        return top(String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ")
            guard words.count == 2, let pid = Int32(words[0]), let percent = Double(words[1]),
                  percent > 0, pid != ps.processIdentifier else { return nil }
            return (appName(pid), percent)
        })
    }

    /// Helper processes are grouped under the main app's name.
    private func appName(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else {
            return proc_name(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : "pid \(pid)"
        }
        let parts = String(cString: buffer).split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? "pid \(pid)"
    }

    private func top(_ list: [(String, Double)]) -> [AppUsage] {
        var sums: [String: Double] = [:]
        for (name, percent) in list { sums[name, default: 0] += percent }
        return sums.filter { $0.value >= 0.5 }.sorted { $0.value > $1.value }.prefix(5)
            .map { AppUsage(name: $0.key, percent: $0.value) }
    }
}
