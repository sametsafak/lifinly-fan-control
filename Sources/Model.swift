import SwiftUI
import ServiceManagement

struct Point: Codable, Identifiable, Hashable {
    var id = UUID()
    var temp: Double
    var percent: Double
}

struct Preset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var points: [Point]
    /// If true, the curve follows the palm rest temperature instead of the chip.
    var palm: Bool?

    var usesPalm: Bool { palm == true }

    static let coolHands: Preset = {
        var p = make("Serin eller", [(32, 0), (34, 30), (36, 60), (38, 85), (40, 100)])
        p.palm = true
        return p
    }()

    /// Safety floor: whatever the preset says, a hot chip keeps the fans at least this fast.
    static let chipGuard = make("", [(70, 0), (90, 100)])

    /// Linear interpolation between points.
    func percent(at t: Double) -> Double {
        let p = points.sorted { $0.temp < $1.temp }
        guard let first = p.first, let last = p.last else { return 100 }
        if t <= first.temp { return first.percent }
        for (a, b) in zip(p, p.dropFirst()) where t <= b.temp {
            return b.temp == a.temp ? b.percent : a.percent + (b.percent - a.percent) * (t - a.temp) / (b.temp - a.temp)
        }
        return last.percent
    }

    static let builtIn = defaults + [coolHands]

    /// Built-in preset with the same name; none for user presets.
    var original: Preset? { Preset.builtIn.first { $0.name == name } }

    func matches(_ other: Preset) -> Bool {
        usesPalm == other.usesPalm && points.map { [$0.temp, $0.percent] } == other.points.map { [$0.temp, $0.percent] }
    }

    static func make(_ name: String, _ pairs: [(Double, Double)]) -> Preset {
        Preset(name: name, points: pairs.map { Point(temp: $0.0, percent: $0.1) })
    }

    static let defaults = [
        make("Dengeli", [(55, 0), (70, 35), (80, 65), (90, 100)]),
        make("Serin", [(40, 25), (55, 55), (65, 80), (75, 100)]),
        make("Tam güç", [(0, 100)]),
    ]
}

struct Sample: Identifiable {
    let id = UUID()
    let date: Date
    let temp: Double
    let fan: Double
    let palm: Double
    let gpu: Double
}

struct Reading: Identifiable {
    var id: String { key }
    let key: String
    let value: Double
}

struct ModeChange: Identifiable {
    let id = UUID()
    let date: Date
    let name: String
}

/// Values that can be shown in the menu bar.
enum Metric: String, CaseIterable {
    case none, temp, cpu, gpu, fan, rpm, palm

    /// Short name for tight spaces.
    var short: String {
        switch self {
        case .none: ""
        case .temp: L("CPU sıcaklığı", "CPU temp")
        case .cpu: L("CPU yükü", "CPU load")
        case .gpu: L("GPU yükü", "GPU load")
        case .fan: L("Fan gücü", "Fan power")
        case .rpm: L("Fan devri", "Fan speed")
        case .palm: L("Bilek sıcaklığı", "Palm temp")
        }
    }

    var title: String {
        switch self {
        case .none: L("Yok", "None")
        case .temp: L("İşlemci sıcaklığı", "CPU temperature")
        case .cpu: L("CPU kullanımı", "CPU usage")
        case .gpu: L("GPU kullanımı", "GPU usage")
        case .fan: L("Fan gücü", "Fan power")
        case .rpm: L("Fan devri", "Fan speed")
        case .palm: L("Bilek desteği sıcaklığı", "Palm rest temperature")
        }
    }
}

/// Up to two bars and two text lines, each chosen separately.
struct MenuBarLayout: Equatable {
    var bar1 = Metric.cpu
    var bar2 = Metric.fan
    var top = Metric.temp
    var bottom = Metric.fan

    var all: [Metric] { [bar1, bar2, top, bottom] }

    static var saved: MenuBarLayout {
        let d = UserDefaults.standard
        var layout = MenuBarLayout()
        // Legacy "below the temperature" setting.
        switch d.string(forKey: "menuDetail") {
        case "rpm": layout.bar2 = .rpm; layout.bottom = .rpm
        case "none": layout.bottom = .none
        default: break
        }
        func read(_ key: String, _ value: inout Metric) {
            if let m = d.string(forKey: key).flatMap(Metric.init) { value = m }
        }
        read("menuBar1", &layout.bar1)
        read("menuBar2", &layout.bar2)
        read("menuTop", &layout.top)
        read("menuBottom", &layout.bottom)
        return layout
    }

    func save() {
        for (key, value) in zip(["menuBar1", "menuBar2", "menuTop", "menuBottom"], all) {
            UserDefaults.standard.set(value.rawValue, forKey: key)
        }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var presets: [Preset] { didSet { save() } }
    /// Unsaved preset edits; fans follow the old curve until saved.
    @Published var drafts: [UUID: Preset] = [:]
    /// nil = Apple (managed by macOS)
    @Published var active: UUID? { didSet { UserDefaults.standard.set(active?.uuidString, forKey: "active")
        if active != oldValue {
            // Keep labels from overlapping on repeated tries.
            if let last = changes.last, Date().timeIntervalSince(last.date) < 15 { changes.removeLast() }
            changes.append(ModeChange(date: Date(), name: modeName)); tick() } } }
    /// Last hour (one sample every 2 seconds)
    var history: [Sample] = []
    @Published var changes: [ModeChange] = []
    var fanPercent = 0.0
    /// Each fan's own percentage
    var fanPercents: [Double] = []
    @Published var menuBar = MenuBarLayout.saved {
        didSet { menuBar.save(); tick() }
    }
    @Published var language = Language.saved {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }
    var temp = 0.0
    /// macOS thermal state; above nominal the system may be throttling.
    var thermal = ProcessInfo.ThermalState.nominal
    /// Fake thermal state for testing; not saved, doesn't affect fans.
    @Published var simulatedThermal: ProcessInfo.ThermalState? { didSet { tick() } }
    /// Test: ramps CPU load from 0% to 100%; only affects the menu bar.
    @Published var simulatedCPU: Double?
    func simulateLoad() {
        guard simulatedCPU == nil else { return }
        simulatedCPU = 0
        Task {
            for v in stride(from: 0.0, through: 100, by: 5) {
                simulatedCPU = v
                try? await Task.sleep(for: .milliseconds(400))
            }
            try? await Task.sleep(for: .seconds(2))
            simulatedCPU = nil
        }
    }
    /// Set while the measured CPU clock stays low under load (direct build only).
    var slowClock: (ghz: Double, max: Double)?
#if !APPSTORE
    private let clock = CPUClock()
#endif
    var throttleText: String? {
        if slowClock != nil { return L("CPU throttling var", "CPU is throttling") }
        return switch thermal {
        case .nominal: nil
        case .fair: L("Hafif CPU throttling olabilir", "Possible light CPU throttling")
        default: L("CPU throttling var", "CPU is throttling")
        }
    }
    var throttleDetail: String {
        if let slowClock {
            let now = String(format: "%.1f", slowClock.ghz), top = String(format: "%.1f", slowClock.max)
            return L("Yük altında \(now) GHz'de kalıyor (en fazla \(top) GHz).", "Only \(now) GHz under load (up to \(top) GHz).")
        }
        return thermal == .fair ? L("macOS sıcaklık yüzünden CPU hızını düşürüyor olabilir.", "macOS may be lowering CPU speed due to heat.")
            : L("macOS yüksek sıcaklık yüzünden CPU hızını düşürüyor.", "macOS is lowering CPU speed due to high heat.")
    }
    var throttleColor: NSColor { thermal.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? .systemRed : .systemOrange }
    /// Color of the menu bar warning; nil while there is nothing to warn about.
    var warningColor: NSColor? { throttleText == nil ? nil : throttleColor }
    /// CPU/GPU usage; measured only while the panel or window is open.
    var usage = Usage()
    private let usageReader = UsageReader()
    var rpm: [Int] = []
    /// The user turned the floor off on purpose; the 95°C full-speed rule still applies.
    @Published var floorOff = UserDefaults.standard.bool(forKey: "floorOff") {
        didSet { UserDefaults.standard.set(floorOff, forKey: "floorOff"); tick() }
    }
    @Published var helperOK = false
    /// Don't show onboarding again if the user removed the helper on purpose.
    @Published var helperRemoved = false
    @Published var loginItem = SMAppService.mainApp.status == .enabled

    private let smc = SMC()
    private let sensors: [String]
    private let allSensors: [String]
    /// Palm rest sensors
    var palms: [Reading] = []
    private var timer: Timer?
    /// Measures every 2 s while the panel or window is open, every 4 s otherwise.
    var watched = false {
        didSet { guard watched != oldValue else { return }
            schedule()
            if watched { tick() } }
    }
    private var sentManual = false
    /// The menu bar is notified on every measurement.
    var onMeasure: (() -> Void)?

    /// The UI isn't redrawn while the window is hidden.
    private func publish() {
        if watched { objectWillChange.send() }
        onMeasure?()
    }

    init() {
        let data = UserDefaults.standard.data(forKey: "presets")
        presets = data.flatMap { try? JSONDecoder().decode([Preset].self, from: $0) } ?? Preset.defaults
        active = UserDefaults.standard.string(forKey: "active").flatMap(UUID.init)
        // Tp/Te: CPU cores, Tg: graphics
        allSensors = (smc?.keys().filter { $0.hasPrefix("T") } ?? []).sorted()
        sensors = allSensors.filter { $0.hasPrefix("Tp") || $0.hasPrefix("Te") || $0.hasPrefix("Tg") }
        if !UserDefaults.standard.bool(forKey: "addedCoolHands") {
            presets.append(Preset.coolHands)
            UserDefaults.standard.set(true, forKey: "addedCoolHands")
            UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: "presets")
        }
        // Cool could end up with the same points as Balanced; move it to the new curve once.
        if !UserDefaults.standard.bool(forKey: "coolerSerin") {
            if let i = presets.firstIndex(where: { $0.name == "Serin" && !$0.usesPalm }) {
                presets[i].points = Preset.defaults[1].points
            }
            UserDefaults.standard.set(true, forKey: "coolerSerin")
            UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: "presets")
        }
        schedule()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            _ = sendHelper("auto")
        }
        tick()
    }

    private func schedule() {
        timer?.invalidate()
        let new = Timer(timeInterval: watched ? 2 : 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        new.tolerance = watched ? 0.5 : 1 // coalesce wakeups with other work
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    private let reader = SensorReader()
    /// All sensors, read in the background so the UI doesn't stall.
    func allReadings() async -> [Reading] { await reader.read(allSensors) }

    func readings(_ keys: [String]? = nil) -> [Reading] {
        (keys ?? allSensors).compactMap { key in
            guard let v = smc?.read(key), v > 10, v < 130 else { return nil }
            return Reading(key: key, value: v)
        }
    }

    private func average(_ keys: [String]) -> Double {
        let v = keys.compactMap { smc?.read($0) }.filter { $0 > 10 && $0 < 130 }
        return v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count)
    }

    func tick() {
        thermal = simulatedThermal ?? ProcessInfo.processInfo.thermalState
#if !APPSTORE
        // Low Power Mode slows the CPU on purpose; that isn't throttling.
        clock?.measure()
        let slow = clock?.slow
        slowClock = simulatedThermal != nil || ProcessInfo.processInfo.isLowPowerModeEnabled ? nil : slow.map { ($0.ghz, $0.maxGHz) }
#endif
        guard let smc else { return }
        let now = max(average(sensors.filter { !$0.hasPrefix("Tg") }), average(sensors.filter { $0.hasPrefix("Tg") }))
        // Smooth so fans don't oscillate on spikes; react faster to rises.
        temp = temp == 0 ? now : temp + (now - temp) * (now > temp ? (watched ? 0.5 : 0.75) : (watched ? 0.15 : 0.28))
        rpm = (0..<smc.fanCount).map { Int(smc.read("F\($0)Ac") ?? 0) }

        fanPercents = rpm.indices.map { i in
            guard let lo = smc.read("F\(i)Mn"), let hi = smc.read("F\(i)Mx"), hi > lo else { return 0 }
            return min(max((Double(rpm[i]) - lo) / (hi - lo) * 100, 0), 100)
        }
        fanPercent = fanPercents.isEmpty ? 0 : fanPercents.reduce(0, +) / Double(fanPercents.count)
        palms = readings(["Ts0P", "Ts1P"])
        // No process list while closed; only totals for the menu bar tooltip.
        if watched {
            Task { usage = await usageReader.read(); publish() }
        } else {
            Task { let t = await usageReader.totals(); usage.cpu = t.cpu; usage.gpu = t.gpu; publish() }
        }
        if history.last.map({ Date().timeIntervalSince($0.date) >= 1.5 }) ?? true {
            history.append(Sample(date: Date(), temp: temp, fan: fanPercent, palm: palms.map(\.value).max() ?? 0, gpu: usage.gpu))
            if history.count > 1800 { history.removeFirst(history.count - 1800) }
        }

        if let preset = presets.first(where: { $0.id == active }) {
            // Full speed if the temperature can't be read or is above 95°C.
            let palm = palms.map(\.value).max() ?? 0
            var percent = max(preset.percent(at: preset.usesPalm ? palm : temp), floorPercent(at: temp))
            if now <= 0 || now >= 95 || (preset.usesPalm && palm <= 0) { percent = 100 }
            setHelperOK(sendHelper("set \(percent)"))
            sentManual = true
        } else if !sentManual && helperOK && FileManager.default.fileExists(atPath: helperSocket) {
            // In Apple mode macOS already owns the fans; don't wake the helper.
        } else {
            let ok = sendHelper("auto")
            setHelperOK(ok || (!sentManual && FileManager.default.fileExists(atPath: helperSocket)))
            if ok { sentManual = false }
        }
        publish()
    }

    /// Reassigning the same value would redraw the UI too.
    private func setHelperOK(_ ok: Bool) { if helperOK != ok { helperOK = ok } }

    /// Safety floor; applies to presets only, in Apple mode macOS owns the fans.
    func floorPercent(at t: Double) -> Double { floorOff ? 0 : Preset.chipGuard.percent(at: t) }

    var modeName: String { presets.first { $0.id == active }.map { presetName($0.name) } ?? "Apple" }
    var averageRPM: Int { rpm.isEmpty ? 0 : rpm.reduce(0, +) / rpm.count }

    func setLoginItem(_ on: Bool) {
        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        loginItem = SMAppService.mainApp.status == .enabled
    }

    func installHelper() {
        let helper = (Bundle.main.resourcePath ?? "") + "/fanim-helper"
        if runAsAdmin(installScript, ["\(getuid())", helper, helperHash]) { helperRemoved = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tick() }
    }

    /// The helper returns the fans to macOS when it stops.
    func uninstallHelper() {
        guard runAsAdmin(uninstallScript) else { return }
        helperRemoved = true
        sentManual = false
        active = nil
        tick()
    }

    /// Runs a built-in script through macOS's own admin password prompt.
    private func runAsAdmin(_ script: String, _ arguments: [String] = []) -> Bool {
        let quoted = arguments.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let command = "echo \(script) | base64 -D | /bin/sh -s -- \(quoted.joined(separator: " "))"
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(command)\" with administrator privileges")?.executeAndReturnError(&error)
        return error == nil
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: "presets")
    }
}

/// Has its own SMC connection; reading hundreds of keys takes tens of milliseconds.
private actor SensorReader {
    private let smc = SMC()
    func read(_ keys: [String]) -> [Reading] {
        keys.compactMap { key in
            guard let v = smc?.read(key), v > 10, v < 130 else { return nil }
            return Reading(key: key, value: v)
        }
    }
}
