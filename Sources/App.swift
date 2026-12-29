import Combine
import SwiftUI

@main
struct FanControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    let model = Model()
    private var window: NSWindow?
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var outsideClicks: Any?
    private var updates: AnyCancellable?
    private var drawn = ""
    private var shown: [Metric: Double] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        // Finder squeezes the bundle icon into a square; setting it as a custom icon keeps it round.
        // Once is enough; doing it on every launch leaves large images in memory.
        if !FileManager.default.fileExists(atPath: Bundle.main.bundlePath + "/Icon\r"),
           let round = Bundle.main.image(forResource: "Round") {
            NSWorkspace.shared.setIcon(round, forFile: Bundle.main.bundlePath, options: [])
        }
        if !model.helperOK || CommandLine.arguments.contains("--show") || CommandLine.arguments.contains("--onboarding") || UserDefaults.standard.bool(forKey: "showOnLaunch") {
            showWindow()
        }
    }

    /// MenuBarExtra adds wide padding; NSStatusItem lets the width match the image.
    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        popover.behavior = .transient
        popover.delegate = self
        updates = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateStatusItem() }
        model.onMeasure = { [weak self] in self?.updateStatusItem() }
        updateStatusItem()
    }

    private func updateStatusItem() {
        updateToolTip()
        // Don't redraw the menu bar for small jitter around a threshold (redrawing is the expensive part).
        let layout = model.menuBar
        for metric in Set(layout.all) where metric != .none {
            let now = model.value(metric)
            let step: Double = switch metric {
            case .rpm: 50
            case .cpu, .gpu: 5
            case .fan: 2
            default: 1
            }
            if shown[metric].map({ abs(now - $0) >= step || (now != $0 && (now == 0 || now == 100)) }) ?? true { shown[metric] = now }
        }
        let key = layout.all.map { "\($0.rawValue):\(Int(shown[$0] ?? 0))" }.joined(separator: "|") + "|\(isTurkish)|\(model.thermal.rawValue)"
        guard key != drawn else { return }
        drawn = key
        let image = menuImage(layout, shown, warning: model.thermal == .nominal ? nil : model.throttleColor)
        statusItem.button?.image = image
        statusItem.length = image.size.width
    }

    /// Tooltip explaining what each menu bar element is.
    private func updateToolTip() {
        // First, what the menu bar parts are.
        let layout = model.menuBar
        func color(_ m: Metric) -> String {
            switch m {
            case .fan, .rpm: L(" (beyaz)", " (white)")
            case .cpu: L(" (yüke göre renk)", " (colored by load)")
            case .gpu: L(" (mor)", " (purple)")
            case .temp, .palm: L(" (sıcaklığa göre renk)", " (colored by temperature)")
            case .none: ""
            }
        }
        var key: [String] = []
        let bars = [layout.bar1, layout.bar2].filter { $0 != .none }
        for (i, m) in bars.enumerated() {
            let side = bars.count == 1 ? L("Çubuk", "Bar") : i == 0 ? L("Sol çubuk", "Left bar") : L("Sağ çubuk", "Right bar")
            key.append("\(side): \(m.title)\(color(m))")
        }
        if layout.top != .none { key.append(L("Üst yazı: ", "Top text: ") + layout.top.title) }
        if layout.bottom != .none { key.append(L("Alt yazı: ", "Bottom text: ") + layout.bottom.title) }
        var lines = key + [
            "──────────",
            L("İşlemci sıcaklığı: \(Int(model.temp))°", "CPU temperature: \(Int(model.temp))°"),
            L("CPU kullanımı: ", "CPU usage: ") + pct(model.usage.cpu),
            L("GPU kullanımı: ", "GPU usage: ") + pct(model.usage.gpu),
            L("Fan gücü: ", "Fan power: ") + pct(model.fanPercent) + " · \(model.averageRPM) rpm",
        ]
        if let palm = model.palms.map(\.value).max() {
            lines.append(L("Bilek desteği: \(Int(palm.rounded()))°", "Palm rest: \(Int(palm.rounded()))°"))
        }
        if let warning = model.throttleText { lines.insert("⚠️ " + warning, at: 0) }
        let tip = lines.joined(separator: "\n")
        if statusItem.button?.toolTip != tip { statusItem.button?.toolTip = tip }
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        // The panel exists only while open, so it costs no CPU or memory when closed.
        let host = NSHostingController(rootView: PanelView(model: model) { [weak self] in
            self?.popover.performClose(nil)
            self?.showWindow()
        })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        model.watched = true
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        // .transient misses outside clicks while the app is inactive, so we watch them separately.
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.popover.performClose(nil)
        }
    }

    /// Reopening the app from Finder shows the main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Returns freed memory to the system.
    private func releaseMemory() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { _ = malloc_zone_pressure_relief(nil, 0) }
    }

    func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: MainView(model: model))
            host.sizingOptions = [] // the window decides the size
            let w = NSWindow(contentViewController: host)
            w.title = "Lifinly Fan Control"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 920, height: 720))
            w.delegate = self
            w.contentMinSize = NSSize(width: 420, height: 420)
            w.center()
            w.setFrameAutosaveName("main2") // remember the size; rename when the default changes
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        // macOS squares the bundle icon, so set a round one at runtime for the Dock.
        // Without downsizing, AppKit keeps a 32 MB copy for the Dock icon.
        if let round = Bundle.main.image(forResource: "Round") {
            round.size = NSSize(width: 128, height: 128)
            NSApp.applicationIconImage = round
        }
        model.watched = true
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        model.watched = windowVisible
        releaseMemory()
    }

    /// A minimized or fully covered window counts as not visible.
    private var windowVisible: Bool { window?.occlusionState.contains(.visible) ?? false }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.watched = popover.isShown || windowVisible
    }

    func windowWillClose(_ notification: Notification) {
        let closed = window
        closed?.saveFrame(usingName: "main2")
        closed?.setFrameAutosaveName("")
        window = nil
        model.watched = popover.isShown
        DispatchQueue.main.async {
            // Leaving the Dock while still the active app makes the menu bar jump, so hand focus back first.
            NSApp.hide(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if self.window == nil { NSApp.setActivationPolicy(.accessory) }
            }
            closed?.contentViewController = nil
            self.releaseMemory()
        }
    }
}

extension Model {
    func value(_ metric: Metric) -> Double {
        switch metric {
        case .temp: temp
        case .cpu: simulatedCPU ?? usage.cpu
        case .gpu: usage.gpu
        case .fan: fanPercent
        case .rpm: Double(averageRPM)
        case .palm: palms.map(\.value).max() ?? 0
        case .none: 0
        }
    }
}

/// Bar fill (0-1) and color. Temperature: 35° empty, 100° full; palm rest 25-45°; RPM 0-6000.
func barStyle(_ metric: Metric, _ v: Double) -> (level: Double, color: NSColor) {
    switch metric {
    case .temp: ((v - 35) / 65, temperatureColor(v))
    case .palm: ((v - 25) / 20, temperatureColor(v * 2))
    case .cpu: (v / 100, v < 45 ? .systemGreen : v < 72 ? NSColor(colorSpace: .sRGB, hue: 0.55, saturation: 0.75, brightness: 1, alpha: 1) : NSColor(heat(v))) // green, blue, orange, red
    case .gpu: (v / 100, .systemPurple)
    case .rpm: (v / 6000, .labelColor)
    default: (v / 100, .labelColor)
    }
}

/// Drawn as an image because the menu bar doesn't support two lines of text.
@MainActor
func menuImage(_ layout: MenuBarLayout, _ values: [Metric: Double], warning: NSColor? = nil) -> NSImage {
    func text(_ m: Metric) -> String {
        let v = values[m] ?? 0
        return switch m {
        case .temp, .palm: "\(Int(v))°"
        case .cpu, .gpu, .fan: pct(v)
        case .rpm: "\(Int(v))"
        case .none: ""
        }
    }
    let lines = [layout.top, layout.bottom].filter { $0 != .none }
    var bars = [layout.bar1, layout.bar2].filter { $0 != .none }
    // If everything is "None", keep something to click.
    if lines.isEmpty && bars.isEmpty { bars = [.temp] }
    let font = NSFont.monospacedDigitSystemFont(ofSize: lines.count == 1 ? 12 : 9, weight: .semibold)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
    // Width is fixed for two digits; three digits (100%) are squeezed horizontally, leaving no gap on the right.
    let widest = lines.map { m -> String in
        switch m {
        case .temp, .palm: "99°"
        case .rpm: "8888"
        default: pct(99)
        }
    }
    let textWidth = ceil(widest.map { $0.size(withAttributes: attributes).width }.max() ?? 0)
    let slot: CGFloat = 6, gap: CGFloat = 2
    let barsWidth = bars.isEmpty ? 0 : CGFloat(bars.count) * (slot + gap) - gap
    let textX = bars.isEmpty || lines.isEmpty ? barsWidth : barsWidth + 3
    // Throttling warning sits leftmost and only then takes space.
    let sign = "⚠️"
    let signStyle: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12)]
    let signSize = sign.size(withAttributes: signStyle)
    let lead = warning == nil ? 0 : ceil(signSize.width) + 3
    let image = NSImage(size: NSSize(width: lead + textX + textWidth, height: 22), flipped: false) { _ in
        if warning != nil {
            sign.draw(at: NSPoint(x: 0, y: (22 - signSize.height) / 2), withAttributes: signStyle)
            let shift = NSAffineTransform()
            shift.translateX(by: lead, yBy: 0)
            shift.concat()
        }
        // While throttling, outline the CPU (or temperature) bar; if neither exists, all of them.
        let hasCPU = bars.contains { $0 == .cpu || $0 == .temp }
        for (i, metric) in bars.enumerated() {
            let v = values[metric] ?? 0
            let (level, color) = barStyle(metric, v)
            let frame = NSRect(x: CGFloat(i) * (slot + gap) + 0.5, y: 2.5, width: slot - 1, height: 17)
            let alert = hasCPU && metric != .cpu && metric != .temp ? nil : warning
            (alert ?? NSColor.labelColor.withAlphaComponent(0.5)).setStroke()
            let outline = NSBezierPath(roundedRect: frame, xRadius: 2, yRadius: 2)
            outline.lineWidth = alert == nil ? 1 : 1.5
            outline.stroke()
            let inner = frame.insetBy(dx: 1.5, dy: 1.5)
            color.setFill()
            let height = max(2, inner.height * CGFloat(min(max(level, 0), 1)))
            NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: height), xRadius: 1, yRadius: 1).fill()
        }
        for (i, metric) in lines.enumerated() {
            let string = text(metric)
            let size = string.size(withAttributes: attributes)
            var style = attributes
            if metric == .temp || metric == .palm {
                style[.foregroundColor] = barStyle(metric, values[metric] ?? 0).color
            }
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: textX, yBy: lines.count == 1 ? 3 : (i == 0 ? 10 : 0))
            t.scaleX(by: min(1, textWidth / size.width), yBy: 1)
            t.concat()
            string.draw(at: .zero, withAttributes: style)
            NSGraphicsContext.restoreGraphicsState()
        }
        return true
    }
    image.isTemplate = false // keep the colors; labelColor text adapts to light and dark menu bars
    return image
}

/// Teal up to 50°, yellow at 62°, orange at 72°, red from 90°.
/// Interpolates through hue: RGB mixing gave a dull gray in the middle.
private func temperatureColor(_ t: Double) -> NSColor {
    let stops: [(t: Double, hue: Double)] = [(50, 0.52), (62, 0.14), (72, 0.08), (90, 0)]
    var hue = t < stops[0].t ? stops[0].hue : 0
    for (a, b) in zip(stops, stops.dropFirst()) where t >= a.t && t < b.t {
        hue = a.hue + (b.hue - a.hue) * (t - a.t) / (b.t - a.t)
    }
    return NSColor(colorSpace: .sRGB, hue: CGFloat(hue), saturation: 1, brightness: 0.95, alpha: 1)
}
