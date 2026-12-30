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

#if !APPSTORE
/// Real clock of the performance cores, from the counters powermetrics uses (no root).
/// IOReport is an undocumented library, so this is left out of the App Store build.
/// If a chip names things differently, `sample` returns nil and only the thermal state is used.
final class CPUClock {
    struct Reading {
        /// Average share of time the P cores were working, 0-1.
        let busy: Double
        let ghz: Double
        let maxGHz: Double
    }

    private typealias Channels = @convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias Samples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Text = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Count = @convention(c) (CFDictionary) -> Int32
    private typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias Residency = @convention(c) (CFDictionary, Int32) -> Int64

    private let channels: CFMutableDictionary
    private let subscription: OpaquePointer
    private let samples: Samples
    private let delta: Delta
    private let subgroup: Text
    private let name: Text
    private let count: Count
    private let stateName: StateName
    private let residency: Residency
    /// Clock of each performance state, slowest first.
    private let table: [Double]
    private var last: (sample: CFDictionary, date: Date)?
    private(set) var reading: Reading?
    /// Set once the reading stayed slow for a few measurements.
    private(set) var slow: Reading?
    private var slowSamples = 0

    init?() {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func load<T>(_ symbol: String, _: T.Type) -> T? { dlsym(library, "IOReport" + symbol).map { unsafeBitCast($0, to: T.self) } }
        guard let copy = load("CopyChannelsInGroup", Channels.self), let subscribe = load("CreateSubscription", Subscribe.self),
              let samples = load("CreateSamples", Samples.self), let delta = load("CreateSamplesDelta", Delta.self),
              let subgroup = load("ChannelGetSubGroup", Text.self), let name = load("ChannelGetChannelName", Text.self),
              let count = load("StateGetCount", Count.self), let stateName = load("StateGetNameForIndex", StateName.self),
              let residency = load("StateGetResidency", Residency.self),
              let channels = copy("CPU Stats" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { return nil }
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, channels, &subscribed, 0, nil) else { return nil }

        let pmgr = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("pmgr"))
        defer { IOObjectRelease(pmgr) }
        guard let data = IORegistryEntryCreateCFProperty(pmgr, "voltage-states5-sram" as CFString, nil, 0)?.takeRetainedValue() as? Data
        else { return nil }
        // Pairs of (frequency, voltage); Hz up to M3, kHz from M4.
        let raw = data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count - 7, by: 8).map { Double(bytes.loadUnaligned(fromByteOffset: $0, as: UInt32.self)) }
        }.filter { $0 > 0 }
        guard let top = raw.max() else { return nil }
        table = raw.map { $0 / (top > 100_000_000 ? 1e9 : 1e6) }

        self.channels = channels
        self.subscription = subscription
        self.samples = samples
        self.delta = delta
        self.subgroup = subgroup
        self.name = name
        self.count = count
        self.stateName = stateName
        self.residency = residency
    }

    /// Averages since the previous call; does nothing if called again too soon.
    func measure() {
        if let last, Date().timeIntervalSince(last.date) < 1.5 { return }
        guard let now = samples(subscription, channels, nil)?.takeRetainedValue() else { return }
        defer { last = (now, Date()) }
        guard let last, let difference = delta(last.sample, now, nil)?.takeRetainedValue(),
              let list = (difference as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return }
        var busy: [Double] = [], clocks: [Double] = []
        for channel in list.map({ $0 as CFDictionary }) {
            let kind = subgroup(channel)?.takeUnretainedValue() as String? ?? ""
            let title = name(channel)?.takeUnretainedValue() as String? ?? ""
            var total = 0.0, active: [Double] = []
            for i in 0..<count(channel) {
                let time = Double(residency(channel, i))
                total += time
                let state = stateName(channel, i)?.takeUnretainedValue() as String? ?? ""
                if !["IDLE", "DOWN", "OFF"].contains(state) { active.append(time) }
            }
            let working = active.reduce(0, +)
            guard total > 0 else { continue }
            if kind == "CPU Core Performance States", title.contains("PCPU") { busy.append(working / total) }
            // CPM is the clock the cluster really ran at; CPU is only what was asked for.
            if kind == "CPU Complex Performance States", title.contains("PCPM"), working > 0, active.count == table.count {
                clocks.append(zip(active, table).reduce(0) { $0 + $1.0 * $1.1 } / working)
            }
        }
        reading = busy.isEmpty || clocks.isEmpty ? nil : Reading(busy: busy.reduce(0, +) / Double(busy.count),
                                                                 ghz: clocks.reduce(0, +) / Double(clocks.count), maxGHz: table.max()!)
        judge(reading)
    }

    /// Keeps the reading in `slow` if the P cores stayed well under full speed while busy for a few measurements.
    /// All cores together normally run at about 90% of the top clock; idle cores slow down on their own.
    func judge(_ reading: Reading?) {
        let low = reading.map { $0.busy >= 0.6 && $0.ghz < $0.maxGHz * 0.85 } ?? false
        slowSamples = low ? slowSamples + 1 : 0
        slow = slowSamples >= 3 ? reading : nil
    }
}
#endif
