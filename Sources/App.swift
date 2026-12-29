import Combine
import SwiftUI

@main
struct FanControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

/// The menu bar panel. A borderless panel can't become key by default, which Esc and the chart hover need.
private final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Holds the panel's shadow as a fixed picture, in a window behind the panel. macOS re-blurs the shadow of
/// a see-through window on every frame drawn in or under it; that, not the spinning fans, was the GPU cost.
private final class ShadowWindow: NSPanel {
    init(radius: CGFloat) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = ShadowView(radius: radius)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    func surround(_ frame: NSRect) {
        let m = ShadowView.margin
        let around = NSRect(x: frame.minX - m, y: frame.minY - m - ShadowView.drop, width: frame.width + 2 * m, height: frame.height + 2 * m)
        if self.frame != around { setFrame(around, display: true) }
    }
}

/// Matches the macOS window shadow: a soft blur, slightly lower than the window, and a thin dark rim.
private final class ShadowView: NSView {
    static let margin: CGFloat = 24, drop: CGFloat = 4
    /// With its shadow, macOS also draws a faint light line inside the edge of dark windows.
    static let highlight = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.1) : .clear }
    private let radius: CGFloat

    init(radius: CGFloat) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.contents = picture(dark: dark, scale: scale)
        layer?.contentsScale = scale
        // Only the middle stretches, so one small picture fits any panel size.
        layer?.contentsCenter = CGRect(x: 0.5, y: 0.5, width: 0.001, height: 0.001)
    }

    private func picture(dark: Bool, scale: CGFloat) -> CGImage? {
        let m = Self.margin, side: CGFloat = 120
        let pixels = Int((side + 2 * m) * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        // The picture sits `drop` lower than the panel, so the blur is centered and the rim is moved up.
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: CGRect(x: m, y: m, width: side, height: side)).cgPath
        // Shadow offset and blur are in pixels. The shape itself is drawn outside the picture.
        let away = side + 4 * m
        c.saveGState()
        c.setShadow(offset: CGSize(width: away * scale, height: 0), blur: 17 * scale, color: CGColor(gray: 0, alpha: dark ? 0.3 : 0.24))
        c.translateBy(x: -away, y: 0)
        c.addPath(shape)
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.fillPath()
        c.restoreGState()
        c.translateBy(x: 0, y: Self.drop)
        for (width, alpha) in dark ? [(2.0, 0.17), (1, 0.82)] : [(2.0, 0.115), (1, 0.18)] {
            c.addPath(shape)
            c.setLineWidth(width)
            c.setStrokeColor(CGColor(gray: 0, alpha: alpha))
            c.strokePath()
        }
        return c.makeImage()
    }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    private var window: NSWindow?
    private var statusItem: NSStatusItem!
    private var panel: NSPanel?
    private var shadow: ShadowWindow?
    private var monitors: [Any] = []
    private var updates: AnyCancellable?
    private var drawn = ""
    private var bubble: NSPopover?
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
        Updater.shared.canRestart = { [weak self] in
            guard let self else { return false }
            return !model.watched && model.drafts.isEmpty
        }
        // A moment later, so the menu bar icon is in place.
        Updater.shared.announce = { [weak self] updated in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.showBubble(updated: updated) }
        }
        Updater.shared.start()
    }

    /// MenuBarExtra adds wide padding; NSStatusItem lets the width match the image.
    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let other = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid()
            MainActor.assumeIsolated { if other { self?.closePanel() } }
        }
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

    /// A flat panel instead of NSPopover: the popover's glass made WindowServer re-blur
    /// the whole panel on every frame of the spinning fans.
    @objc private func togglePanel() {
        closeBubble()
        if let event = NSApp.currentEvent, event.type == .rightMouseDown || event.modifierFlags.contains(.control) {
            return showMenu()
        }
        if panel != nil { return closePanel() }
        // The panel exists only while open, so it costs no CPU or memory when closed.
        let radius: CGFloat = 14
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let content = PanelView(model: model) { [weak self] in
            self?.closePanel()
            self?.showWindow()
        }
        .background(Color(nsColor: .windowBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.15)))
        .overlay(shape.strokeBorder(Color(nsColor: ShadowView.highlight)).allowsHitTesting(false))
        // The panel is resized here, after layout. Left to the hosting controller it was resized from inside
        // its own layout pass, which could recurse until the stack overflowed (throttling warning, window open).
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
            DispatchQueue.main.async { self?.resizePanel(size) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = NSHostingController(rootView: content)
        host.sizingOptions = []
        let new = MenuPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.contentViewController = host
        new.isOpaque = false // only for the rounded corners
        new.backgroundColor = .clear
        new.hasShadow = false // see ShadowWindow
        new.level = .popUpMenu
        new.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        new.hidesOnDeactivate = false
        new.isReleasedWhenClosed = false
        new.delegate = self
        new.setContentSize(host.sizeThatFits(in: .zero))
        panel = new
        let shade = ShadowWindow(radius: radius)
        shade.level = new.level
        shade.collectionBehavior = new.collectionBehavior
        shadow = shade
        placePanel()
        new.addChildWindow(shade, ordered: .below)
        model.watched = true
        new.makeKeyAndOrderFront(nil)
        watchOutsideClicks()
    }

    /// Right click (or Control-click) on the menu bar icon.
    private func showMenu() {
        closePanel()
        let menu = NSMenu()
        menu.addItem(ActionItem(L("Lifinly Fan Control'ü aç", "Open Lifinly Fan Control")) { [weak self] in self?.showWindow() })
        menu.addItem(ActionItem(L("Ayarlar…", "Settings…")) { [weak self] in self?.showSettings() })
        if model.helperOK {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: L("Fan modu", "Fan mode")))
            let modes: [(UUID?, String)] = [(nil, "Apple")] + model.presets.map { ($0.id, $0.name.isEmpty ? L("(adsız)", "(unnamed)") : presetName($0.name)) }
            for (id, name) in modes {
                let item = ActionItem(name) { [weak self] in self?.model.active = id }
                item.state = model.active == id ? .on : .off
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let updater = Updater.shared
        if let latest = updater.latest {
            menu.addItem(ActionItem(L("Güncelle (sürüm \(latest))", "Update to version \(latest)")) { Task { await updater.install(manual: true) } })
        } else {
            menu.addItem(ActionItem(L("Güncellemeleri denetle", "Check for updates")) { [weak self] in
                self?.showSettings()
                Task { await updater.check() }
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem(L("Çıkış", "Quit")) { NSApp.terminate(nil) })
        // Attached only for this click, so a left click still opens the panel.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func showSettings() {
        UserDefaults.standard.set(Page.settings.rawValue, forKey: "page")
        showWindow()
    }

    private func showBubble(updated: Bool) {
        closeBubble()
        guard panel == nil, let button = statusItem.button else { return }
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        let host = NSHostingController(rootView: UpdateBubble(updated: updated) { [weak self] in self?.closeBubble() })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        bubble = popover
        guard updated else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak popover] in
            if self?.bubble === popover { self?.closeBubble() }
        }
    }

    private func closeBubble() {
        bubble?.close()
        bubble = nil
    }

    /// Centered under the menu bar icon, kept on screen.
    private func placePanel() {
        guard let panel, let icon = statusItem.button?.window else { return }
        let screen = (icon.screen ?? NSScreen.main)?.visibleFrame ?? icon.frame
        let x = min(max(icon.frame.midX - panel.frame.width / 2, screen.minX + 8), screen.maxX - panel.frame.width - 8)
        let origin = NSPoint(x: x, y: icon.frame.minY - 4 - panel.frame.height)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        shadow?.surround(panel.frame)
    }

    /// The content can grow (warnings, buttons).
    private func resizePanel(_ size: CGSize) {
        guard let panel, size.width > 0, size.height > 0, panel.frame.size != size else { return }
        panel.setContentSize(size)
    }

    /// Keeps the top edge under the menu bar.
    func windowDidResize(_ notification: Notification) {
        if notification.object as? NSWindow === panel { placePanel() }
    }

    private func closePanel() {
        guard let panel else { return }
        self.panel = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        if let shadow {
            panel.removeChildWindow(shadow)
            shadow.orderOut(nil)
        }
        shadow = nil
        panel.orderOut(nil)
        panel.contentViewController = nil
        model.watched = windowVisible
        Updater.shared.closed()
        releaseMemory()
    }

    /// Closes the panel on a click outside it or on Esc. Clicks on the menu bar icon are left to togglePanel.
    private func watchOutsideClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Recent macOS delivers menu bar clicks through another process, so the global monitor sees our icon too.
        let global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            guard let self, !(statusItem.button?.window?.frame.contains(NSEvent.mouseLocation) ?? false) else { return }
            closePanel()
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode != 53 { return event } // Esc
                closePanel()
                return nil
            }
            // Only our main window closes it; menus and tooltips opened from the panel don't.
            if event.window != nil, event.window === window { closePanel() }
            return event
        }
        monitors = [global, local].compactMap { $0 }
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

    /// A minimized or fully covered window counts as not visible.
    private var windowVisible: Bool { window?.occlusionState.contains(.visible) ?? false }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.watched = panel != nil || windowVisible
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        let closed = window
        closed?.saveFrame(usingName: "main2")
        closed?.setFrameAutosaveName("")
        window = nil
        model.watched = panel != nil
        Updater.shared.closed()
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
