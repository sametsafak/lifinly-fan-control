import SwiftUI
import Charts
import Combine

// MARK: - Shared components

private let sky = Color(red: 0.22, green: 0.74, blue: 0.97)
private let azure = Color(red: 0.31, green: 0.45, blue: 0.98)

/// Box fills: neutral when cool, colored only when warm (so dark mode doesn't get muddy).
private func boxFill(_ color: Color) -> Color {
    color == sky || color == azure ? .primary.opacity(0.06) : color.opacity(0.2)
}

func heat(_ t: Double) -> Color {
    t < 55 ? azure : t < 72 ? sky : t < 85 ? .orange : .red
}

/// Fan gauge colors: light blue, blue, then pastel yellow and coral as speed rises.
func fanColors(_ level: Double) -> [Color] {
    let blue = Color(red: 0.24, green: 0.55, blue: 0.96)
    let yellow = blue.mix(with: Color(red: 1, green: 0.85, blue: 0.48), by: min(max((level - 0.5) / 0.2, 0), 1))
    let coral = yellow.mix(with: Color(red: 1, green: 0.48, blue: 0.45), by: min(max((level - 0.7) / 0.2, 0), 1))
    return [Color(red: 0.5, green: 0.72, blue: 1), blue, yellow, coral]
}

/// Icon color: same as the tip of the gauge.
func fanHeat(_ level: Double) -> Color { fanColors(level)[3] }

func mood(_ t: Double) -> String {
    t < 60 ? L("Serin", "Cool") : t < 75 ? "Normal" : t < 85 ? L("Isınıyor", "Warm") : L("Çok sıcak", "Very hot")
}

/// Palm rest thresholds are much lower than chip thresholds.
func palmHeat(_ t: Double) -> Color {
    t < 33 ? azure : t < 36 ? sky : t < 39 ? .orange : .red
}

private let brand = LinearGradient(colors: [Color(red: 0.2, green: 0.75, blue: 0.85), Color(red: 0.18, green: 0.45, blue: 0.95)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)

/// The bundled icon, so macOS's cached old one doesn't show.
@MainActor private let appIcon = Bundle.main.image(forResource: "Round") ?? NSApp.applicationIconImage!

/// Window background, chosen in Settings.
enum Backdrop: String, CaseIterable {
    case night = "Gece", ocean = "Okyanus", aurora = "Mor", sunset = "Gün batımı", rose = "Gül", plain = "Sade"
    case matte = "Mat", frost = "Mat Cam", glass = "Cam", leather = "Deri", starry = "Yıldızlı Gece"

    var title: String {
        switch self {
        case .night: L("Gece", "Night")
        case .ocean: L("Okyanus", "Ocean")
        case .aurora: L("Mor", "Purple")
        case .sunset: L("Gün batımı", "Sunset")
        case .rose: L("Gül", "Rose")
        case .plain: L("Sade", "Plain")
        case .matte: L("Mat", "Matte")
        case .frost: L("Mat Cam", "Frosted glass")
        case .glass: L("Cam", "Glass")
        case .leather: L("Deri", "Leather")
        case .starry: L("Yıldızlı Gece", "Starry night")
        }
    }

    private var colors: [Color] {
        func c(_ hex: Int) -> Color {
            Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
        }
        return switch self {
        case .night: [c(0x3B5BDB), c(0x22306E), c(0x0B1026)]
        case .ocean: [c(0x22C1E0), c(0x2563EB), c(0x1E1B6B)]
        case .aurora: [c(0x8B5CF6), c(0x4338CA), c(0x0F1B4D)]
        case .sunset: [c(0xF59E0B), c(0xDB2777), c(0x4C1D95)]
        case .rose: [c(0xF472B6), c(0x7C3AED), c(0x1E1B4B)]
        case .plain, .matte, .frost, .glass, .leather, .starry: []
        }
    }

    /// Translucent so text stays readable in light and dark mode.
    var gradient: LinearGradient {
        if let theme {
            return LinearGradient(colors: [theme.top, theme.bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: colors.isEmpty ? [.clear] : colors.map { $0.opacity(0.38) },
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Equal-width columns; fewer columns as space shrinks.
struct FlowGrid: Layout {
    var minWidth: CGFloat
    var maxColumns: Int
    var spacing: CGFloat = 10

    private func rows(_ width: CGFloat, _ views: Subviews) -> (column: CGFloat, rows: [(views: [LayoutSubview], height: CGFloat)]) {
        let count = max(1, min(maxColumns, Int((width + spacing) / (minWidth + spacing))))
        let column = max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        let all = Array(views)
        return (column, stride(from: 0, to: all.count, by: count).map { start in
            let row = Array(all[start..<min(start + count, all.count)])
            return (row, row.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0)
        })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: CGFloat(maxColumns) * (minWidth + spacing) - spacing, height: 0)).width
        let fit = width.isFinite ? width : CGFloat(maxColumns) * (minWidth + spacing) - spacing
        let grid = rows(fit, subviews)
        return CGSize(width: fit, height: grid.rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(grid.rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let grid = rows(bounds.width, subviews)
        var y = bounds.minY
        for row in grid.rows {
            for (i, view) in row.views.enumerated() {
                view.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (grid.column + spacing), y: y),
                           proposal: ProposedViewSize(width: grid.column, height: row.height))
            }
            y += row.height + spacing
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    @AppStorage("backdrop") private var backdrop = Backdrop.night
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(CardFace(theme: backdrop))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private let corner = RoundedRectangle(cornerRadius: 7, style: .continuous)

/// Button background: the calendar's look on its themes, the app's own on the color backdrops.
struct ButtonSurface<Themed: InsettableShape, Plain: Shape>: ViewModifier {
    let shape: Themed
    let plain: Plain
    var on = true
    /// Fill when on; nil (and blue, on themes) means the accent.
    var color: Color? = nil
    /// Fill opacity when off.
    var idle = 0.09
    var pressed = false
    var small = false
    @AppStorage("backdrop") private var backdrop = Backdrop.night
    @State private var hover = false

    func body(content: Content) -> some View {
        let label = content.foregroundStyle(on ? Color.white : .primary)
        if let accent = backdrop.accent {
            label
                .background {
                    if on || idle > 0 {
                        ButtonFace(theme: backdrop, shape: shape, tint: on ? (color == .blue ? nil : color) ?? accent.fill : nil,
                                   hover: hover, pressed: pressed, small: small)
                    } else {
                        shape.fill(.primary.opacity(hover ? 0.1 : 0))
                    }
                }
                .contentShape(shape)
                .scaleEffect(pressed ? 0.9 : 1)
                .animation(.easeOut(duration: 0.12), value: pressed)
                .animation(.easeOut(duration: 0.12), value: hover)
                .onHover { hover = $0 }
        } else {
            label
                .background(on ? color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(brand) : AnyShapeStyle(.primary.opacity(idle)), in: plain)
                .opacity(pressed ? 0.7 : 1)
                .contentShape(plain)
        }
    }
}

struct PillButton: ButtonStyle {
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .rounded, weight: .semibold))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .modifier(ButtonSurface(shape: Capsule(), plain: corner, on: filled, pressed: configuration.isPressed))
    }
}

/// Small filled button (Save, Cancel).
struct TintButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded, weight: .bold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .modifier(ButtonSurface(shape: Capsule(), plain: corner, color: color, pressed: configuration.isPressed, small: true))
    }
}

/// Segmented control: the calendar's capsule on its themes, the system one otherwise.
struct Segments<Value: Hashable>: View {
    @Binding var selection: Value
    let items: [(value: Value, title: String)]
    @AppStorage("backdrop") private var backdrop = Backdrop.night
    @Namespace private var space

    var body: some View {
        if let accent = backdrop.accent {
            HStack(spacing: 0) {
                ForEach(items, id: \.value) { item in
                    let on = item.value == selection
                    Button { withAnimation(.snappy(duration: 0.24)) { selection = item.value } } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                            .foregroundStyle(backdrop == .leather ? .primary : on ? accent.text.mix(with: .primary, by: 0.4) : .primary.opacity(0.9))
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background {
                        if on {
                            ButtonFace(theme: backdrop, shape: Capsule(), small: true)
                                .padding(3)
                                .matchedGeometryEffect(id: "lens", in: space)
                        }
                    }
                }
            }
            .frame(height: 34)
            .background(ButtonFace(theme: backdrop, shape: Capsule(), well: true))
        } else {
            Picker("", selection: $selection) {
                ForEach(items, id: \.value) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.segmented).labelsHidden()
        }
    }
}

/// Floppy disk icon; not in SF Symbols. Even-odd fill leaves the shutter and label empty.
struct Floppy: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
            CGRect(origin: p(x, y), size: CGSize(width: r.width * w, height: r.height * h))
        }
        var path = Path()
        path.addLines([p(0, 0), p(0.76, 0), p(1, 0.24), p(1, 1), p(0, 1)])
        path.closeSubpath()
        path.addRect(box(0.22, 0.08, 0.46, 0.27))
        path.addRect(box(0.18, 0.55, 0.64, 0.35))
        return path
    }
}

/// 3/4 circle gauge.
struct Ring<Center: View>: View {
    let value: Double
    let color: Color
    var size: CGFloat = 116
    var line: CGFloat = 11
    var fan = false
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            arc(1).stroke(.primary.opacity(0.08), style: StrokeStyle(lineWidth: line, lineCap: .round))
            // Core Animation paints the arc; SwiftUI redrew the gradient on the CPU every frame.
            SweepArc(level: min(max(value, 0.001), 1), stops: sweep, line: line)
                .padding(-line)
                .allowsHitTesting(false)
            center
        }
        .frame(width: size, height: size)
    }

    /// Gradient along the filled part. The seam sits in the bottom gap (90°) so round caps don't spill over.
    private var sweep: [Gradient.Stop] {
        let level = min(max(value, 0.001), 1)
        let end = (45 + 270 * level) / 360
        if fan {
            // Coral starts just before the end of the filled part and runs to the tip.
            return zip(fanColors(level), [0, 0.24, 0.47, 0.72]).map {
                Gradient.Stop(color: $0, location: 0.125 + (end - 0.125) * $1)
            }
        }
        // The hot end darkens to red, the cold end to navy.
        let hot = color == .orange || color == .red
        let deep = hot ? Color(red: 0.75, green: 0, blue: 0.2) : Color(red: 0.22, green: 0.08, blue: 0.82)
        return [.init(color: color.mix(with: .white, by: 0.35), location: 0.125),
                                       .init(color: color, location: (0.125 + end) / 2),
                                       .init(color: color.mix(with: deep, by: 0.4), location: end)]
    }

    private func arc(_ part: Double) -> some Shape {
        Circle().trim(from: 0, to: 0.75 * part).rotation(.degrees(135))
    }
}

/// Filled part of the ring: angular gradient masked to an arc.
private struct SweepArc: NSViewRepresentable {
    let level: Double
    /// Stops start at the bottom gap (90°) and go a full turn clockwise.
    let stops: [Gradient.Stop]
    let line: CGFloat

    func makeNSView(context: Context) -> SweepNSView { SweepNSView() }

    func updateNSView(_ view: SweepNSView, context: Context) {
        view.update(level: level, colors: stops.map { $0.color.resolve(in: context.environment).cgColor },
                    locations: stops.map { NSNumber(value: Double($0.location)) }, line: line)
    }
}

private final class SweepNSView: NSView {
    private let gradient = CAGradientLayer()
    private let arc = CAShapeLayer()
    private var line: CGFloat = 0
    private var drawn = false

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.type = .conic
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        arc.fillColor = nil
        arc.strokeColor = .black
        arc.lineCap = .round
        gradient.mask = arc
        layer?.addSublayer(gradient)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        arc.frame = gradient.bounds
        arc.lineWidth = line
        // The view is `line` wider than the ring so the stroke doesn't clip.
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: max(bounds.width / 2 - line, 0),
                    startAngle: .pi * 0.75, endAngle: .pi * 2.25, clockwise: false)
        arc.path = path
        CATransaction.commit()
    }

    func update(level: Double, colors: [CGColor], locations: [NSNumber], line: CGFloat) {
        self.line = line
        needsLayout = true
        CATransaction.begin()
        if drawn {
            CATransaction.setAnimationDuration(0.8)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        gradient.colors = colors
        gradient.locations = locations
        arc.strokeEnd = level
        CATransaction.commit()
        drawn = true
    }
}

/// Spins with fan speed. Core Animation does the rotation, so it doesn't stutter while sensors are read or the UI updates.
private struct Spin<Content: View>: View {
    let content: Content
    let rpm: Int
    /// If true, a faint blade trail appears as speed rises (fan gauges, not the app logo).
    var trail = false
    /// The image is redrawn only when the view changes.
    var key: AnyHashable = 0
    @Environment(\.displayScale) private var scale
    @State private var cache = SpinCache()

    var body: some View {
        content.hidden().overlay {
            GeometryReader { geo in
                // The trail appears at 3000 rpm and is fully visible at 5000.
                SpinLayer(image: render(geo.size), rpm: rpm,
                          trail: trail ? min(max(Double(rpm - 3000) / 2000, 0), 1) : 0)
            }
            .allowsHitTesting(false)
        }
    }

    @MainActor private func render(_ size: CGSize) -> CGImage? {
        let wanted: [AnyHashable] = [key, size.width, size.height, scale]
        if cache.key == wanted { return cache.image }
        let renderer = ImageRenderer(content: content.frame(width: size.width, height: size.height))
        renderer.scale = max(scale, 2)
        cache.key = wanted
        cache.image = renderer.cgImage
        return cache.image
    }
}

private final class SpinCache {
    var key: [AnyHashable] = []
    var image: CGImage?
}

private extension View {
    func spinning(rpm: Int, trail: Bool = false, key: AnyHashable = 0) -> some View { Spin(content: self, rpm: rpm, trail: trail, key: key) }
}

private struct SpinLayer: NSViewRepresentable {
    let image: CGImage?
    let rpm: Int
    let trail: Double

    func makeNSView(context: Context) -> SpinNSView { SpinNSView() }

    func updateNSView(_ view: SpinNSView, context: Context) {
        // 2000 rpm ≈ 100°/s, 6000 rpm ≈ 900°/s.
        view.update(image: image, speed: min(pow(Double(rpm) / 1000, 2) * 25, 900), trail: trail)
    }
}

private final class SpinNSView: NSView {
    private let spinner = CALayer()
    /// Bottom to top: far trail, near trail, the fan itself.
    private let copies = [CALayer(), CALayer(), CALayer()]
    private var speed = 0.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(spinner)
        for (copy, turn) in zip(copies, [36.0, 18, 0]) {
            copy.setAffineTransform(CGAffineTransform(rotationAngle: turn * .pi / 180))
            copy.contentsGravity = .resizeAspect
            spinner.addSublayer(copy)
        }
        copies[0].opacity = 0
        copies[1].opacity = 0
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [spinner] + copies {
            l.bounds = CGRect(origin: .zero, size: bounds.size)
            l.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    /// The animation is dropped when the panel reopens; restart it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { spin() }
    }

    func update(image: CGImage?, speed new: Double, trail: Double) {
        // Fade color and trail changes.
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.8)
        copies.forEach { $0.contents = image }
        copies[0].opacity = Float(0.18 * trail)
        copies[1].opacity = Float(0.35 * trail)
        CATransaction.commit()
        needsLayout = true
        if abs(new - speed) > max(speed * 0.02, 0.5) || spinner.animation(forKey: "spin") == nil {
            speed = new
            spin()
        }
    }

    /// Continue at the new speed from the current angle, without a jump.
    private func spin() {
        let angle = (spinner.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double) ?? 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spinner.setValue(angle, forKeyPath: "transform.rotation.z")
        spinner.removeAnimation(forKey: "spin")
        if speed > 0 {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = angle
            turn.toValue = angle - 2 * Double.pi
            turn.duration = 360 / speed
            turn.repeatCount = .infinity
            turn.isRemovedOnCompletion = false
            // Every frame costs WindowServer time; 30 a second is enough for a small fan.
            turn.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            spinner.add(turn, forKey: "spin")
        }
        CATransaction.commit()
    }
}

/// The fan from the app icon; spins with fan speed.
struct SpinningLogo: View {
    let rpm: Int
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(red: 0.37, green: 0.94, blue: 0.82), Color(red: 0.17, green: 0.55, blue: 0.96), Color(red: 0.16, green: 0.17, blue: 0.56)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(.white.opacity(0.16)).padding(size / 28)
            Blades().fill(.white)
                .spinning(rpm: rpm)
            Circle().fill(.white).frame(width: size * 12 / 56, height: size * 12 / 56)
            Circle().fill(sky.gradient).frame(width: size / 8, height: size / 8)
        }
        .frame(width: size, height: size)
    }
}

/// Same blade as in Tools/icon.swift (relative to the 664-unit outer circle).
private struct Blades: Shape {
    func path(in rect: CGRect) -> Path {
        var blade = Path()
        blade.move(to: CGPoint(x: -30, y: 60))
        blade.addCurve(to: CGPoint(x: 40, y: 290), control1: CGPoint(x: -120, y: 150), control2: CGPoint(x: -90, y: 290))
        blade.addCurve(to: CGPoint(x: 150, y: 215), control1: CGPoint(x: 110, y: 295), control2: CGPoint(x: 160, y: 265))
        blade.addCurve(to: CGPoint(x: 55, y: 40), control1: CGPoint(x: 135, y: 150), control2: CGPoint(x: 55, y: 130))
        blade.closeSubpath()
        let scale = rect.width / 720 * 0.85
        var all = Path()
        for i in 0..<5 {
            all.addPath(blade, transform: CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: scale, y: -scale).rotated(by: Double(i) * 2 * .pi / 5))
        }
        return all
    }
}

// MARK: - Main window

enum Page: String, CaseIterable {
    case status = "Durum", sensors = "Sensörler", presets = "Presetler", settings = "Ayarlar"

    var title: String {
        switch self {
        case .status: L("Durum", "Status")
        case .sensors: L("Sensörler", "Sensors")
        case .presets: L("Presetler", "Presets")
        case .settings: L("Ayarlar", "Settings")
        }
    }

    var icon: String {
        switch self {
        case .status: "gauge.with.needle"
        case .sensors: "thermometer.medium"
        case .presets: "slider.horizontal.3"
        case .settings: "gearshape.fill"
        }
    }
}

struct MainView: View {
    @ObservedObject var model: Model
    @AppStorage("page") private var page = Page.status
    @State private var sensor = ""
    @AppStorage("backdrop") private var backdrop = Backdrop.night
    @State private var postponed = false
    private let forceOnboarding = CommandLine.arguments.contains("--onboarding")

    var body: some View {
        ZStack {
            GeometryReader { window in
            let compact = window.size.width < 700
            HStack(spacing: 0) {
                sidebar(compact: compact)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(page.title).font(.system(size: 26, weight: .bold, design: .rounded))
                        if !model.helperOK { banner }
                        ThrottleWarning(model: model)
                        switch page {
                        case .status: StatusView(model: model) { sensor = "Bilek desteği"; page = .sensors }
                        case .sensors: SensorsView(model: model, selected: $sensor)
                        case .presets: PresetsView(model: model)
                        case .settings: SettingsView(model: model)
                        }
                    }
                    .padding(.horizontal, compact ? 14 : 22).padding(.top, 34).padding(.bottom, 22)
                }
            }
            }
            if (!model.helperOK || forceOnboarding) && !postponed && !model.helperRemoved {
                Onboarding(model: model) { postponed = true }
            }
        }
        .id(model.language) // redraw all text when the language changes
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdrop.ground)
        .ignoresSafeArea()
        .fontDesign(.rounded)
    }

    private var banner: some View {
        let warning = Label(L("Fan yardımcısı kurulu değil; fanları henüz yönetemiyorum.", "The fan helper isn’t installed; I can’t control the fans yet."), systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
        let install = Button(L("Kur…", "Install…")) { model.installHelper() }.buttonStyle(PillButton())
        return Card(padding: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { warning; Spacer(); install }
                VStack(alignment: .leading, spacing: 8) { warning; install }
            }
        }
    }

    private func sidebar(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { page = .status } label: {
                HStack(spacing: 8) {
                    SpinningLogo(rpm: model.averageRPM, size: 40)
                    if !compact { Text("Lifinly\nFan Control").font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(2).fixedSize() }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 16)
            ForEach(Page.allCases, id: \.self) { p in
                Button { page = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.icon).frame(width: 20)
                        if !compact {
                            Text(p.title)
                            Spacer()
                        }
                    }
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .modifier(ButtonSurface(shape: Capsule(), plain: RoundedRectangle(cornerRadius: 10), on: page == p, idle: 0))
                }
                .buttonStyle(.plain)
                .help(p.title)
            }
            Spacer()
            if !compact {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Aktif mod", "Active mode")).font(.caption).foregroundStyle(.secondary)
                    Text(model.modeName).font(.headline)
                    Text("\(Int(model.temp))°C · \(pct(model.fanPercent))").font(.caption).monospacedDigit()
                }
                .padding(10)
            }
        }
        .padding(.horizontal, 12).padding(.top, 40).padding(.bottom, 10)
        .frame(width: compact ? 64 : 180)
        .background(.primary.opacity(0.05))
    }
}

struct Onboarding: View {
    @ObservedObject var model: Model
    let later: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 16) {
                Image(nsImage: appIcon).resizable().frame(width: 110, height: 110)
                Text(L("Lifinly Fan Control'e hoş geldin", "Welcome to Lifinly Fan Control")).font(.system(size: 26, weight: .bold, design: .rounded))
                Text(L("Fanları yönetebilmem için küçük bir yardımcıyı bir kez kurman gerekiyor.", "To control the fans, you need to install a small helper once."))
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 10) {
                    Label(L("Mac şifreni macOS'un kendi penceresine yazarsın", "You type your Mac password into macOS’s own dialog"), systemImage: "lock.fill")
                    Label(L("Yardımcı yalnızca fan hızını ayarlar", "The helper only sets the fan speed"), systemImage: "fan.fill")
                    Label(L("Uygulama kapanırsa fanlar macOS'a geri döner", "If the app quits, macOS takes the fans back"), systemImage: "arrow.uturn.backward")
                }
                .foregroundStyle(.secondary)
                Button(L("Yardımcıyı kur", "Install helper")) { model.installHelper() }.buttonStyle(PillButton())
                Button(L("Şimdilik sadece sıcaklıkları göster", "Just show temperatures for now"), action: later).buttonStyle(.link)
            }
            .padding(32)
            .frame(maxWidth: 440)
            .background(.background, in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.25), radius: 30, y: 10)
            .padding(16)
        }
    }
}

// MARK: - Menu bar panel

private extension View {
    /// Shows the time under the cursor on the chart.
    func trackingDate(_ date: Binding<Date?>) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point) = phase, let frame = proxy.plotFrame {
                            date.wrappedValue = proxy.value(atX: point.x - geo[frame].minX)
                        } else {
                            date.wrappedValue = nil
                        }
                    }
            }
        }
    }
}

private func nearest(_ samples: [Sample], to date: Date?) -> Sample? {
    guard let date else { return nil }
    return samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
}

private func legend(_ title: String, _ color: Color) -> some View {
    HStack(spacing: 4) {
        Circle().fill(color).frame(width: 6, height: 6)
        Text(title).font(.caption2).foregroundStyle(.secondary)
    }
}

/// Chart in the small panel; hover to see values at that moment.
private struct PanelChart: View {
    let samples: [Sample]
    @State private var pointer: Date?

    var body: some View {
        let hovered = nearest(samples, to: pointer)
        let s = hovered ?? samples.last
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                legend(s.map { L("İşlemci \(Int($0.temp))°", "CPU \(Int($0.temp))°") } ?? L("İşlemci °C", "CPU °C"), .orange)
                legend(s.flatMap { $0.palm > 0 ? L("Bilek desteği \(Int($0.palm.rounded()))°", "Palm rest \(Int($0.palm.rounded()))°") : nil } ?? L("Bilek desteği °C", "Palm rest °C"), .pink)
                legend(s.map { "Fan \(pct($0.fan))" } ?? "Fan %", .blue)
                legend(s.map { "GPU \(pct($0.gpu))" } ?? "GPU %", .green)
            }
            .monospacedDigit()
            Chart {
                ForEach(samples) { s in
                    LineMark(x: .value("Zaman", s.date), y: .value("Değer", s.temp), series: .value("Seri", "işlemci"))
                        .foregroundStyle(.orange)
                    if s.palm > 0 {
                        LineMark(x: .value("Zaman", s.date), y: .value("Değer", s.palm), series: .value("Seri", "avuç"))
                            .foregroundStyle(.pink)
                    }
                    LineMark(x: .value("Zaman", s.date), y: .value("Değer", s.fan), series: .value("Seri", "fan"))
                        .foregroundStyle(.blue)
                    LineMark(x: .value("Zaman", s.date), y: .value("Değer", s.gpu), series: .value("Seri", "gpu"))
                        .foregroundStyle(.green)
                }
                if let hovered {
                    RuleMark(x: .value("Zaman", hovered.date)).foregroundStyle(.secondary)
                }
            }
            .chartXScale(domain: Date().addingTimeInterval(-300)...Date())
            .chartYScale(domain: 0...105)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(values: [0, 50, 100]) }
            .trackingDate($pointer)
            .frame(height: 80)
            .padding(.horizontal, 2)
            Text(hovered.map { $0.date.formatted(date: .omitted, time: .standard) } ?? L("Son 5 dakika", "Last 5 minutes"))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
    }

}

struct ThrottleWarning: View {
    @ObservedObject var model: Model

    var body: some View {
        if let text = model.throttleText {
            HStack(spacing: 10) {
                Text("⚠️").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text).font(.callout.weight(.semibold))
                    Text(model.throttleDetail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: model.throttleColor).opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: model.throttleColor).opacity(0.5)))
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: Model
    let open: () -> Void
    @AppStorage("backdrop") private var backdrop = Backdrop.night

    private var samples: [Sample] {
        let start = Date().addingTimeInterval(-300)
        return model.history.filter { $0.date >= start }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            menuKey
            ThrottleWarning(model: model)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2, alignment: .top), count: 5), spacing: 10) {
                ModeButton(model: model)
                ForEach(model.presets) { ModeButton(model: model, preset: $0) }
            }
            .padding(.bottom, 4)

            HStack(spacing: 6) {
                headline(L("İşlemci", "CPU"), "\(Int(model.temp))°", mood(model.temp), heat(model.temp))
                Button(action: open) { SpinningLogo(rpm: model.averageRPM).contentShape(Circle()) }
                    .buttonStyle(.plain)
                    .help(L("Lifinly Fan Control'ü aç", "Open Lifinly Fan Control"))
                    .frame(maxWidth: .infinity)
                headline(L("Fan gücü", "Fan power"), pct(model.fanPercent), L("Ortalama", "Average"), .blue)
            }

            HStack(spacing: 6) {
                ForEach(Array(model.rpm.enumerated()), id: \.offset) { index, rpm in
                    dial(model.rpm.count == 2 ? (index == 0 ? L("Sol fan", "Left fan") : L("Sağ fan", "Right fan")) : "Fan \(index + 1)",
                         "\(rpm)", "fan.fill", index < model.fanPercents.count ? model.fanPercents[index] / 100 : 0,
                         fanHeat(index < model.fanPercents.count ? model.fanPercents[index] / 100 : 0), fan: true, rpm: rpm)
                }
                if let palm = model.palms.map(\.value).max() {
                    dial(L("Bilek desteği", "Palm rest"), String(format: "%.0f°", palm), "hand.raised.fill", (palm - 25) / 20, palmHeat(palm))
                }
            }
            .padding(.vertical, 8)

            HStack(alignment: .top, spacing: 8) {
                usageBox("CPU", model.usage.cpu, model.usage.topCPU)
                usageBox("GPU", model.usage.gpu, model.usage.topGPU)
            }

            PanelChart(samples: samples)

            if !model.helperOK {
                Button(L("Yardımcıyı kur…", "Install helper…")) { model.installHelper() }.buttonStyle(PillButton())
            }

            Divider()
            HStack {
                Button(L("Lifinly Fan Control'ü aç", "Open Lifinly Fan Control"), action: open).buttonStyle(PillButton())
                Spacer()
                Button(L("Çıkış", "Quit")) { NSApp.terminate(nil) }.buttonStyle(PillButton(filled: false))
            }
        }
        .id(model.language)
        .padding(14)
        .frame(width: 336)
        // Same corner radius as the panel in App.swift.
        .background(backdrop.ground.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .fontDesign(.rounded)
    }

    /// Enlarged menu bar icon: bar names on the left, text names on the right.
    private var menuKey: some View {
        let layout = model.menuBar
        let bars = [layout.bar1, layout.bar2].filter { $0 != .none }
        let lines = [layout.top, layout.bottom].filter { $0 != .none }
        let values = Dictionary(layout.all.map { ($0, model.value($0)) }, uniquingKeysWith: { a, _ in a })
        let image = menuImage(layout, values)
        return HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(Array(bars.enumerated()), id: \.offset) { i, m in
                    HStack(spacing: 4) {
                        Text((bars.count == 1 ? "" : i == 0 ? L("Sol: ", "Left: ") : L("Sağ: ", "Right: ")) + m.short)
                        Capsule().fill(m == .cpu
                            // All CPU load colors, bottom to top.
                            ? AnyShapeStyle(LinearGradient(colors: [20.0, 60, 80, 95].map { Color(nsColor: barStyle(.cpu, $0).color) }, startPoint: .bottom, endPoint: .top))
                            : AnyShapeStyle(Color(nsColor: barStyle(m, values[m] ?? 0).color))).frame(width: 4, height: 12)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            Image(nsImage: image).resizable().frame(width: image.size.width * 2, height: image.size.height * 2)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, m in
                    Text((lines.count == 1 ? "" : i == 0 ? L("Üst: ", "Top: ") : L("Alt: ", "Bottom: ")) + m.short)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        .padding(8)
        .background(CardFace(theme: backdrop, radius: 12))
    }

    /// Same style as the temperature and fan boxes above.
    private func usageBox(_ title: String, _ total: Double, _ apps: [AppUsage]) -> some View {
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(pct(total)).font(.system(.callout, design: .rounded, weight: .bold)).monospacedDigit()
            }
            // Plain shapes: ProgressView animates every change, which costs GPU time.
            Capsule().fill(.primary.opacity(0.1)).frame(height: 4)
                .overlay { Capsule().fill(.blue).scaleEffect(x: min(max(total, 0), 100) / 100, anchor: .leading) }
            // Always 3 rows so the panel doesn't jump while the list fills.
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 4) {
                    Text(i < apps.count ? apps[i].name : " ").lineLimit(1)
                    Spacer(minLength: 0)
                    Text(i < apps.count ? appPct(apps[i].percent) : " ").monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                .font(.caption2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(CardFace(theme: backdrop, radius: 12))
    }

    private func headline(_ title: String, _ value: String, _ note: String, _ color: Color) -> some View {
        return VStack(spacing: 0) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                // Invisible twin on the left so the degree sign doesn't push the digits off center.
                if value.hasSuffix("°") { Text("°").hidden() }
                Text(value)
            }
            .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(color).monospacedDigit()
            Text(note).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(CardFace(theme: backdrop, radius: 12))
    }

    private func dial(_ title: String, _ value: String, _ icon: String, _ level: Double, _ color: Color, fan: Bool = false, rpm: Int = 0) -> some View {
        VStack(spacing: 2) {
            Ring(value: level, color: color, size: 60, line: 6, fan: fan) {
                VStack(spacing: 2) {
                    Text(value).font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
                    Image(systemName: icon).font(.system(size: 10)).foregroundStyle(color)
                        .spinning(rpm: rpm, trail: true, key: color)
                }
            }
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Short description of what a preset does; nil means Apple.
private func presetInfo(_ preset: Preset?) -> String {
    guard let preset else {
        return L("Fanları macOS kendisi yönetir; genelde sessizdir, ısınmaya geç tepki verir.",
                 "macOS manages the fans itself; usually quiet, slow to react to heat.")
    }
    if preset.usesPalm {
        return L("CPU yerine bilek desteğine bakar; ellerin terlemesin diye kasa ısınınca fanları hızlandırır.",
                 "Follows the palm rest instead of the CPU; speeds up the fans as the case warms, to keep your hands cool.")
    }
    return switch preset.name {
    case "Dengeli": L("Günlük kullanım: serinken sessiz, ısındıkça fanlar kademeli hızlanır.",
                      "Everyday use: quiet while cool, fans speed up gradually as it heats up.")
    case "Serin": L("Fanlar erken devreye girer; Mac daha serin kalır ama daha çok ses çıkar.",
                    "Fans kick in early; the Mac stays cooler but is louder.")
    case "Tam güç": L("Fanlar sürekli en yüksek hızda; en serin ve en gürültülü seçenek. Ağır işler için.",
                      "Fans always at maximum; coolest and loudest. For heavy workloads.")
    default: L("Senin presetin: fan hızı çizdiğin eğriye göre CPU sıcaklığını izler.",
               "Your preset: fan speed follows the CPU temperature along your curve.")
    }
}

/// Round mode button; same in the panel and on the Status page.
struct ModeButton: View {
    @ObservedObject var model: Model
    var preset: Preset? = nil

    private var name: String { preset.map { $0.name.isEmpty ? L("(adsız)", "(unnamed)") : presetName($0.name) } ?? "Apple" }

    private var icon: String {
        guard let preset else { return "apple.logo" }
        if preset.usesPalm { return "hand.raised.fill" }
        return switch preset.name {
        case "Dengeli": "circle.lefthalf.filled"
        case "Serin": "snowflake"
        case "Tam güç": "bolt.fill"
        default: "fan.fill"
        }
    }

    var body: some View {
        let on = model.active == preset?.id
        Button { model.active = preset?.id } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .modifier(ButtonSurface(shape: Circle(), plain: Circle(), on: on, idle: 0.11, small: true))
                Text(name).font(.system(size: 10, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? .primary : .secondary)
                    .multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(presetInfo(preset))
    }
}

// MARK: - Status

struct StatusView: View {
    @AppStorage("backdrop") private var backdrop = Backdrop.night
    @ObservedObject var model: Model
    let showPalms: () -> Void
    @State private var minutes = 5.0
    @State private var pointer: Date?

    var body: some View {
        FlowGrid(minWidth: 150, maxColumns: model.rpm.count + (model.palms.isEmpty ? 1 : 2), spacing: 14) {
            Card {
                Text("CPU").font(.headline)
                Ring(value: (model.temp - 20) / 80, color: heat(model.temp)) {
                    VStack(spacing: 2) {
                        Image(systemName: "thermometer.medium").font(.system(size: 22)).foregroundStyle(heat(model.temp))
                        Text("\(Int(model.temp))°").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity)
                Text(mood(model.temp)).font(.caption).frame(maxWidth: .infinity)
            }
            ForEach(Array(model.rpm.enumerated()), id: \.offset) { index, rpm in
                Card {
                    Text(model.rpm.count == 2 ? (index == 0 ? L("Sol fan", "Left fan") : L("Sağ fan", "Right fan")) : "Fan \(index + 1)").font(.headline)
                    Ring(value: model.fanPercent / 100, color: fanHeat(model.fanPercent / 100), fan: true) {
                        VStack(spacing: 2) {
                            Image(systemName: "fan.fill")
                                .font(.system(size: 22)).foregroundStyle(fanHeat(model.fanPercent / 100))
                                .spinning(rpm: rpm, trail: true, key: fanHeat(model.fanPercent / 100))
                            Text("\(rpm)").font(.title3.bold()).monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Text(L("Devir / dakika", "RPM")).font(.caption).frame(maxWidth: .infinity)
                }
            }
            if let palm = model.palms.map(\.value).max() {
                Button(action: showPalms) {
                    Card {
                        HStack {
                            Text(L("Bilek desteği", "Palm rest")).font(.headline).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                .frame(width: 16, height: 16).contentShape(Rectangle())
                                .help(L("Sensörlerde göster", "Show in Sensors"))
                        }
                        // Same scale as the menu bar: 25-45°.
                        Ring(value: (palm - 25) / 20, color: palmHeat(palm)) {
                            VStack(spacing: 2) {
                                Image(systemName: "hand.raised.fill").font(.system(size: 22)).foregroundStyle(palmHeat(palm))
                                Text("\(Int(palm.rounded()))°").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        Text(model.palms.count == 2
                             ? L("Sol \(Int(model.palms[0].value.rounded()))° · Sağ \(Int(model.palms[1].value.rounded()))°",
                                 "Left \(Int(model.palms[0].value.rounded()))° · Right \(Int(model.palms[1].value.rounded()))°")
                             : " ")
                            .font(.caption).monospacedDigit().frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }

        Card(padding: 12) {
            FlowGrid(minWidth: 64, maxColumns: min(model.presets.count + 1, 6), spacing: 4) {
                ForEach([nil] + model.presets.map(Optional.some), id: \.?.id) { ModeButton(model: model, preset: $0) }
            }
        }

        FlowGrid(minWidth: 230, maxColumns: 2, spacing: 14) {
            usageCard("CPU", "cpu", model.usage.cpu, model.usage.topCPU)
            usageCard("GPU", "display", model.usage.gpu, model.usage.topGPU)
        }

        Card {
            HStack {
                Text(L("Ne oldu?", "What happened?")).font(.headline)
                Spacer()
                Segments(selection: $minutes, items: [(5.0, L("5 dk", "5 min")), (15.0, L("15 dk", "15 min")), (60.0, L("1 saat", "1 hour"))])
                    .frame(width: backdrop.accent == nil ? 180 : 220)
            }
            .padding(.bottom, 10)
            chart(L("Sıcaklık (°C)", "Temperature (°C)"), \.temp, .orange, 20...105)
            chart(L("Fan gücü (%)", "Fan power (%)"), \.fan, .blue, 0...105)
            chart(L("GPU kullanımı (%)", "GPU usage (%)"), \.gpu, .green, 0...105)
        }
    }

    private func usageCard(_ title: String, _ icon: String, _ total: Double, _ apps: [AppUsage]) -> some View {
        Card(padding: 12) {
            HStack {
                Label(title, systemImage: icon).font(.headline)
                Spacer()
                Text(pct(total)).font(.title3.bold()).monospacedDigit()
            }
            // Always 3 rows so the card doesn't jump while the list fills.
            ForEach(0..<3, id: \.self) { i in
                HStack {
                    Text(i < apps.count ? apps[i].name : " ").lineLimit(1)
                    Spacer()
                    Text(i < apps.count ? appPct(apps[i].percent) : " ").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout)
            }
        }
    }

    private func chart(_ title: String, _ value: KeyPath<Sample, Double>, _ color: Color, _ range: ClosedRange<Double>) -> some View {
        let now = Date()
        let start = now.addingTimeInterval(-minutes * 60)
        let step = max(1, Int(minutes / 5) * 2)
        let samples = model.history.filter { $0.date >= start && (step == 1 || Int($0.date.timeIntervalSinceReferenceDate / 2) % step == 0) }
        let s = nearest(samples, to: pointer)
        let reading = (s ?? samples.last).map { r in
            let s = r
            var text = pointer == nil ? L("Şimdi", "Now") : s.date.formatted(date: .omitted, time: .standard)
            // Temperatures are written inside the legend.
            if value == \Sample.temp {
            } else if value == \Sample.gpu {
                text += " · GPU " + pct(s.gpu)
            } else {
                text += " · Fan " + pct(s.fan)
            }
            return text
        }
        let shown = s ?? samples.last
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption).foregroundStyle(color)
                if value == \Sample.temp {
                    // Line colors: which is the chip and which the palm rest.
                    legend(L("İşlemci", "CPU") + (shown.map { " \(Int($0.temp))°" } ?? ""), color).padding(.leading, 10)
                    legend(L("Bilek desteği", "Palm rest") + (shown.flatMap { $0.palm > 0 ? " \(Int($0.palm.rounded()))°" : nil } ?? ""), .pink).padding(.leading, 6)
                }
                Spacer()
                Text(reading ?? " ").font(.caption.bold()).monospacedDigit()
            }
            Chart {
                ForEach(samples) { s in
                    AreaMark(x: .value("Zaman", s.date), yStart: .value(title, range.lowerBound), yEnd: .value(title, s[keyPath: value]))
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Zaman", s.date), y: .value(title, s[keyPath: value]), series: .value("Seri", "ana"))
                        .foregroundStyle(color)
                    if value == \Sample.temp, s.palm > 0 {
                        LineMark(x: .value("Zaman", s.date), y: .value(title, s.palm), series: .value("Seri", "avuç"))
                            .foregroundStyle(.pink)
                    }
                }
                ForEach(model.changes.filter { $0.date >= start }) { change in
                    RuleMark(x: .value("Mod", change.date))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .overlay, alignment: .topTrailing) {
                            if value == \Sample.temp {
                                Text(presetName(change.name)).font(.caption2).padding(.trailing, 4).fixedSize()
                            }
                        }
                }
                if let s {
                    RuleMark(x: .value("Zaman", s.date)).foregroundStyle(.secondary)
                    PointMark(x: .value("Zaman", s.date), y: .value(title, s[keyPath: value])).foregroundStyle(color)
                    if value == \Sample.temp, s.palm > 0 {
                        PointMark(x: .value("Zaman", s.date), y: .value(title, s.palm)).foregroundStyle(.pink)
                    }
                }
            }
            .chartXScale(domain: start...now)
            .chartYScale(domain: range)
            .trackingDate($pointer)
            .frame(height: 80)
        }
    }
}

// MARK: - Sensors

private func palmName(_ i: Int) -> String { L("Bilek desteği \(i + 1)", "Palm rest \(i + 1)") }

private struct SensorGroup: Identifiable {
    var id: String { name }
    let name: String
    var title: String {
        let english = ["Bilek desteği": "Palm rest", "İşlemci": "CPU", "Grafik": "GPU", "Bellek": "Memory", "Pil": "Battery", "Hava akışı": "Airflow", "Kablosuz": "Wireless", "Diğer": "Other"]
        return isTurkish ? name : english[name] ?? name
    }
    let icon: String
    let prefixes: [String]
    var items: [Reading] = []
    var max: Double { items.map(\.value).max() ?? 0 }
    var average: Double { items.isEmpty ? 0 : items.map(\.value).reduce(0, +) / Double(items.count) }
}

/// Names follow common community SMC naming; Apple doesn't document them.
private let sensorGroups = [
    SensorGroup(name: "Bilek desteği", icon: "hand.raised.fill", prefixes: ["Ts0P", "Ts1P"]),
    SensorGroup(name: "İşlemci", icon: "cpu.fill", prefixes: ["Tp", "Te"]),
    SensorGroup(name: "Grafik", icon: "display", prefixes: ["Tg"]),
    SensorGroup(name: "Bellek", icon: "memorychip.fill", prefixes: ["Tm"]),
    SensorGroup(name: "SSD", icon: "internaldrive.fill", prefixes: ["TH"]),
    SensorGroup(name: "Pil", icon: "battery.75percent", prefixes: ["TB"]),
    SensorGroup(name: "Hava akışı", icon: "wind", prefixes: ["Ta"]),
    SensorGroup(name: "Kablosuz", icon: "wifi", prefixes: ["TW"]),
    SensorGroup(name: "Diğer", icon: "square.grid.2x2.fill", prefixes: ["T"]),
]

/// Likely meaning of the code; a guess, since Apple doesn't document it.
private func sensorGuess(_ key: String) -> String {
    // order matters: longer, more specific prefixes first
    let table: [(String, String, String)] = [
        ("TCHP", "şarj devresi çevresi", "charging circuit area"),
        ("TCM", "işlemcinin en sıcak noktası", "CPU hottest spot"),
        ("TC", "işlemci çekirdek bölgesi", "CPU core area"),
        ("TPD", "güç yönetim yongası", "power management chip"),
        ("TP", "güç yönetimi devresi", "power management circuit"),
        ("Tp", "performans çekirdeği", "performance core"),
        ("Te", "verimlilik çekirdeği", "efficiency core"),
        ("Tg", "grafik birimi", "GPU"),
        ("Tm", "bellek", "memory"),
        ("TMVR", "bellek voltaj regülatörü", "memory voltage regulator"),
        ("TRD", "voltaj regülatörü", "voltage regulator"),
        ("TVA", "ortam havası", "ambient air"),
        ("TV", "voltaj regülatörü", "voltage regulator"),
        ("TH", "SSD", "SSD"),
        ("Th", "soğutucu bloğu", "heatsink"),
        ("Ts", "kasa yüzeyi", "enclosure surface"),
        ("TS", "kasa yüzeyi", "enclosure surface"),
        ("TB", "pil", "battery"),
        ("TAOL", "ortam (dış hava)", "ambient"),
        ("Ta", "hava akışı", "airflow"),
        ("TW", "Wi-Fi/Bluetooth yongası", "Wi-Fi/Bluetooth chip"),
        ("TDB", "ekran çevresi", "display area"),
        ("TDE", "ekran çevresi", "display area"),
        ("TDT", "ekran çevresi", "display area"),
        ("TDV", "ekran çevresi", "display area"),
        ("TD", "port/Thunderbolt çevresi", "port/Thunderbolt area"),
        ("Td", "ana yonga", "main chip"),
    ]
    guard let hit = table.first(where: { key.hasPrefix($0.0) }) else { return L("işlevi bilinmiyor", "function unknown") }
    return L(hit.1, hit.2)
}

/// The popover window must not swallow the mouse, so the page still scrolls under it.
private struct PassThrough: NSViewRepresentable {
    private final class Probe: NSView {
        override func viewDidMoveToWindow() { window?.ignoresMouseEvents = true }
    }
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// Redraws only when its value or popover changes; "Other" has hundreds of cells.
private struct SensorCell: View, Equatable {
    let key: String
    let label: String
    let value: Double
    let palm: Bool
    let open: Bool
    @Binding var picked: String

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.key == b.key && a.label == b.label && a.value == b.value && a.palm == b.palm && a.open == b.open
    }

    var body: some View {
        let color = palm ? palmHeat(value) : heat(value)
        Button { picked = open ? "" : key } label: {
            VStack(spacing: 1) {
                Text(String(format: "%.1f°", value)).font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(boxFill(color), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(open ? 1 : 0.6), lineWidth: open ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { open }, set: { if !$0 && picked == key { picked = "" } })) {
            Text("\(key): \(sensorGuess(key))").font(.callout).padding(10).background(PassThrough())
        }
    }
}

struct SensorsView: View {
    @ObservedObject var model: Model
    @Binding var selected: String
    /// Sensor whose description is shown.
    @State private var picked = ""

    /// Hundreds of sensors are read every 4 seconds, not on every redraw.
    @State private var snapshot: [Reading] = []
    private let refresh = Timer.publish(every: 4, tolerance: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        var rest = snapshot
        let groups = sensorGroups.map { group in
            var g = group
            g.items = rest.filter { r in g.prefixes.contains { r.key.hasPrefix($0) } }
            rest.removeAll { r in g.items.contains { $0.key == r.key } }
            return g
        }.filter { !$0.items.isEmpty }

        return VStack(spacing: 14) {
            heatMap(groups)

            FlowGrid(minWidth: 160, maxColumns: 3) {
                ForEach(groups) { tile($0) }
            }

            if let g = groups.first(where: { $0.name == selected }) {
                Card {
                    HStack {
                        Label(g.title, systemImage: g.icon).font(.headline)
                        Spacer()
                        Text(L("\(g.items.count) sensör · ortalama \(Int(g.average))°", "\(g.items.count) sensors · average \(Int(g.average))°")).font(.caption).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 6) {
                        ForEach(g.items) { r in
                            SensorCell(key: r.key,
                                       label: g.name == "Bilek desteği" ? palmName(model.palms.firstIndex { $0.key == r.key } ?? 0) : r.key,
                                       value: (r.value * 10).rounded() / 10, palm: g.name == "Bilek desteği",
                                       open: picked == r.key, picked: $picked)
                                .equatable()
                        }
                    }
                }
            } else {
                hottest(groups)
            }

            Text(L("Apple sensörlerin ne olduğunu açıklamıyor; açıklamalar tahminidir.",
                   "Apple doesn't document these sensors; descriptions are best guesses."))
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .task { snapshot = await model.allReadings() }
        .onReceive(refresh) { _ in if model.watched { Task { snapshot = await model.allReadings() } } }
    }

    /// With no selection: the hottest sensors from any area.
    private func hottest(_ groups: [SensorGroup]) -> some View {
        let top = groups.filter { $0.name != "Bilek desteği" }
            .flatMap { g in g.items.map { (reading: $0, group: g) } }
            .sorted { $0.reading.value > $1.reading.value }
            .prefix(6)
        return Card {
            Label(L("En sıcak sensörler", "Hottest sensors"), systemImage: "flame.fill").font(.headline)
            FlowGrid(minWidth: 80, maxColumns: 6, spacing: 6) {
                ForEach(Array(top), id: \.reading.id) { item in
                    VStack(spacing: 1) {
                        Text(String(format: "%.1f°", item.reading.value)).font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(heat(item.reading.value))
                        Text(item.group.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Text(item.reading.key).font(.caption2).foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(heat(item.reading.value).opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(heat(item.reading.value).opacity(0.6)))
                    .help(sensorGuess(item.reading.key))
                }
            }
        }
    }

    /// Color scale from cold to hot. No degrees on purpose; thresholds differ for chip and palm rest.
    private var colorLegend: some View {
        HStack(spacing: 8) {
            Text(L("Soğuk", "Cool"))
            Capsule().fill(LinearGradient(colors: [azure, sky, .orange, .red], startPoint: .leading, endPoint: .trailing))
                .frame(width: 180, height: 6)
            Text(L("Sıcak", "Hot"))
        }
        .font(.caption2).foregroundStyle(.secondary)
    }

    /// Clicking the selected one again clears the selection.
    private func toggle(_ name: String) { selected = selected == name ? "" : name }

    private func tile(_ g: SensorGroup) -> some View {
        let color = g.name == "Bilek desteği" ? palmHeat(g.max) : heat(g.max)
        return Button { toggle(g.name) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: g.icon).foregroundStyle(color).frame(width: 18)
                    Text(g.title).font(.callout.weight(.medium))
                    Spacer()
                    Text("\(Int(g.max))°").font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.08))
                        Capsule().fill(color.gradient).frame(width: geo.size.width * min(max((g.max - 20) / 80, 0.03), 1))
                    }
                }
                .frame(height: 6)
            }
            .padding(12)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected == g.name ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Schematic top view of the computer's insides; positions are approximate.
    private func heatMap(_ groups: [SensorGroup]) -> some View {
        /// Selected: light fill and thin accent line, no glow.
        func zone<S: InsettableShape>(_ name: String, _ shape: S, label: String? = nil, value: Double? = nil, outlined: Bool = true) -> some View {
            let g = groups.first { $0.name == name }
            let v = value ?? g?.max ?? 0
            let color = name == "Bilek desteği" ? palmHeat(v) : heat(v)
            // with no selection each area shows its own temperature color
            let on = selected == name
            let tinted = on || (selected.isEmpty && g != nil)
            return Button { toggle(name) } label: {
                VStack(spacing: 2) {
                    Text(g == nil ? "–" : "\(Int(v))°")
                        .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(tinted || v >= 72 ? color : .primary)
                    Text(label ?? g?.title ?? "").font(.system(size: 10))
                        .foregroundStyle(on ? .primary : .secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(tinted ? color.opacity(on ? 0.16 : 0.22) : .primary.opacity(outlined ? 0.03 : 0), in: shape)
                .overlay(shape.strokeBorder(tinted ? color.opacity(on ? 1 : 0.6) : .primary.opacity(outlined ? 0.14 : 0), lineWidth: on ? 1.5 : 1))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(g == nil)
        }
        func box(_ r: CGFloat = 8) -> RoundedRectangle { RoundedRectangle(cornerRadius: r, style: .continuous) }
        func palm(_ i: Int) -> some View {
            // each box shows its own sensor's value
            zone("Bilek desteği", box(), label: palmName(i), value: i < model.palms.count ? model.palms[i].value : nil)
        }
        let other = selected == "Diğer"
        let chips = ["SSD", "İşlemci", "Grafik", "Bellek", "Kablosuz"]
        func air() -> some View { zone("Hava akışı", Circle()).frame(width: 76, height: 76) }
        var battery: some View { zone("Pil", box()).frame(height: 46) }
        var bottom: some View {
            HStack(spacing: 10) {
                palm(0)
                box().strokeBorder(.primary.opacity(0.14))
                    .overlay(Text("trackpad").font(.system(size: 10)).foregroundStyle(.tertiary))
                    .frame(maxWidth: 180)
                palm(1)
            }
            .frame(height: 70)
        }
        func body<V: View>(_ content: V) -> some View {
            content
                .padding(14)
                .overlay(box(20).strokeBorder(other ? heat(groups.first { $0.name == "Diğer" }?.max ?? 0) : .primary.opacity(0.22), lineWidth: other ? 1.5 : 1))
        }
        return Card {
            ViewThatFits(in: .horizontal) {
                body(VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        air()
                        HStack(spacing: 2) {
                            ForEach(chips, id: \.self) { zone($0, box(6), outlined: false) }
                        }
                        .padding(4)
                        .frame(height: 60)
                        .background(.primary.opacity(0.04), in: box(10))
                        .overlay(box(10).strokeBorder(.primary.opacity(0.14)))
                        air()
                    }
                    battery
                    bottom
                })
                .frame(width: 480)
                // in a narrow window the chips move below the fans
                body(VStack(spacing: 10) {
                    HStack { air(); Spacer(); air() }
                    FlowGrid(minWidth: 64, maxColumns: 5, spacing: 6) {
                        ForEach(chips, id: \.self) { zone($0, box(6)).frame(height: 52) }
                    }
                    battery
                    bottom
                })
            }
            .frame(maxWidth: .infinity)
            colorLegend.frame(maxWidth: .infinity).padding(.top, 8)
        }
    }
}

// MARK: - Presets

struct PresetsView: View {
    @ObservedObject var model: Model
    @State private var selected: UUID?
    @State private var hovered: UUID?
    /// Preset awaiting delete confirmation
    @State private var deleting: Preset?
    /// Point being dragged on the chart
    @State private var dragged: UUID?
    /// Points grow while the mouse is over the chart; most for the grabbable one below it.
    @State private var overChart = false
    @State private var pointed: UUID?
    /// Preset being renamed
    @State private var renaming: UUID?
    @FocusState private var naming: Bool
    /// Apple's own fan management is listed like a preset; not saved or edited.
    private let apple = UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            FlowGrid(minWidth: 104, maxColumns: 5) {
                appleTile
                ForEach(model.presets) { tile(model.drafts[$0.id] ?? $0) }
            }
            .frame(maxWidth: .infinity)
            Button {
                let p = Preset.make(L("Yeni preset", "New preset"), [(60, 20), (85, 100)])
                model.presets.append(p)
                selected = p.id
            } label: {
                Image(systemName: "plus").font(.title2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 96)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Yeni preset", "New preset"))
            .accessibilityLabel(L("Yeni preset", "New preset"))
        }
        .onAppear { selected = selected ?? model.active ?? apple }
        .onChange(of: selected) { if renaming != selected { renaming = nil } }
        .confirmationDialog(L("“\(presetName(deleting?.name ?? ""))” silinsin mi?", "Delete “\(presetName(deleting?.name ?? ""))”?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { preset in
            Button(L("Sil", "Delete"), role: .destructive) { delete(preset.id) }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        }

        if !missing.isEmpty {
            Button(L("Hazır presetleri geri yükle", "Restore built-in presets"), systemImage: "arrow.counterclockwise") {
                selected = missing.first?.id
                model.presets.append(contentsOf: missing)
            }
            .buttonStyle(PillButton(filled: false))
        }

        if let i = model.presets.firstIndex(where: { $0.id == selected }) {
            infoBox(presetInfo(model.drafts[model.presets[i].id] ?? model.presets[i]))
            editor(i)
        } else if selected == apple {
            infoBox(presetInfo(nil) + " " + L("Eğrisi Apple'a ait olduğu için görüntülenemez ve düzenlenemez.", "The curve belongs to Apple, so it can’t be viewed or edited."))
        }
    }

    private func infoBox(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.blue)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Deleted (or renamed) built-in presets.
    private var missing: [Preset] {
        Preset.builtIn.filter { original in !model.presets.contains { $0.name == original.name } }
    }

    private var appleTile: some View {
        Button { selected = apple } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "apple.logo").foregroundStyle(.blue)
                    Text("Apple").font(.callout.weight(.semibold)).lineLimit(1)
                }
                Text(L("macOS yönetir", "Managed by macOS")).font(.caption).foregroundStyle(.secondary)
                    .frame(height: 34)
                Text(model.active == nil ? L("● Aktif", "● Active") : " ").font(.caption2).foregroundStyle(.green)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: 96)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected == apple ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { if selected == apple && model.active != nil { activate(nil) } }
    }

    /// Shown under a selected but inactive box.
    private func activate(_ id: UUID?) -> some View {
        Button { model.active = id } label: {
            Text(L("Etkinleştir", "Activate")).font(.caption.weight(.semibold)).lineLimit(1)
                .frame(maxWidth: .infinity).padding(.vertical, 3)
                .modifier(ButtonSurface(shape: Capsule(), plain: corner, small: true))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8).padding(.bottom, 6)
    }

    private func tile(_ preset: Preset) -> some View {
        Button { selected = preset.id } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: preset.usesPalm ? "hand.raised.fill" : "fan.fill").foregroundStyle(.blue)
                    Text(preset.name.isEmpty ? L("(adsız)", "(unnamed)") : presetName(preset.name)).font(.callout.weight(.semibold)).lineLimit(1)
                }
                Sparkline(preset: preset).stroke(brand, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .frame(height: 34)
                Text(model.drafts[preset.id] != nil ? L("● Kaydedilmedi", "● Unsaved") : model.active == preset.id ? L("● Aktif", "● Active") : " ")
                    .font(.caption2).foregroundStyle(model.drafts[preset.id] != nil ? .orange : .green).lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: 96)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected == preset.id ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { if selected == preset.id && model.active != preset.id { activate(preset.id) } }
        .overlay(alignment: .topTrailing) { if hovered == preset.id && renaming != preset.id && model.drafts[preset.id] == nil { actions(preset) } }
        .onHover { hovered = $0 ? preset.id : hovered == preset.id ? nil : hovered }
        .contextMenu {
            Button(L("Düzenle", "Edit"), systemImage: "pencil") { edit(preset.id) }
            if model.drafts[preset.id] != nil {
                Button(L("Kaydet", "Save"), systemImage: "square.and.arrow.down") { save(preset.id) }
                Button(L("Vazgeç", "Cancel"), systemImage: "xmark") { cancel(preset.id) }
            }
            if let original = preset.original, !preset.matches(original) {
                Button(L("Varsayılana dön", "Reset to default"), systemImage: "arrow.counterclockwise") { reset(preset.id) }
            }
            Button(L("Sil", "Delete"), systemImage: "trash", role: .destructive) { deleting = preset }
        }
    }

    /// Delete button shown on hover; clicking the box is enough to edit.
    private func actions(_ preset: Preset) -> some View {
        Button(L("Sil", "Delete"), systemImage: "trash") { deleting = preset }
            .help(L("Sil", "Delete"))
            .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .padding(5)
    }

    private func edit(_ id: UUID) {
        selected = id
        renaming = id
        // The name field gets focus after it appears.
        DispatchQueue.main.async { naming = true }
    }

    private func save(_ id: UUID) {
        guard let draft = model.drafts[id], let i = model.presets.firstIndex(where: { $0.id == id }) else { return }
        model.presets[i] = draft
        model.drafts[id] = nil
        renaming = nil
    }

    private func cancel(_ id: UUID) {
        model.drafts[id] = nil
        renaming = nil
    }

    /// Loads the built-in curve into the draft; saved with the save button.
    private func reset(_ id: UUID) {
        guard let i = model.presets.firstIndex(where: { $0.id == id }) else { return }
        let preset = draft(i)
        guard let original = preset.wrappedValue.original else { return }
        var new = preset.wrappedValue
        new.palm = original.palm
        // If the curve already matches, keep point IDs so no needless save is asked.
        if !new.matches(original) { new.points = original.points }
        preset.wrappedValue = new
    }

    /// Edited state; kept as a draft if it differs from the saved one.
    private func draft(_ i: Int) -> Binding<Preset> {
        let saved = model.presets[i]
        return Binding(get: { model.drafts[saved.id] ?? saved },
                       set: { new in model.drafts[saved.id] = new == model.presets.first { $0.id == saved.id } ? nil : new })
    }

    private func delete(_ id: UUID) {
        if model.active == id { model.active = nil }
        model.presets.removeAll { $0.id == id }
        model.drafts[id] = nil
        if selected == id { selected = model.presets.first?.id ?? apple }
    }

    @ViewBuilder private func editor(_ i: Int) -> some View {
        let binding = draft(i)
        let preset = binding.wrappedValue
        Card {
            HStack(spacing: 8) {
                if renaming == preset.id {
                    TextField(L("Ad", "Name"), text: Binding(get: { presetName(binding.wrappedValue.name) },
                                                    set: { if $0 != presetName(binding.wrappedValue.name) { binding.wrappedValue.name = $0 } }))
                        .textFieldStyle(.roundedBorder).font(.title3.bold()).frame(maxWidth: 220)
                        .focused($naming)
                        .onSubmit { renaming = nil }
                        .onExitCommand { renaming = nil }
                        .onChange(of: naming) { if !naming { renaming = nil } }
                } else {
                    Text(preset.name.isEmpty ? L("(adsız)", "(unnamed)") : presetName(preset.name)).font(.title3.bold())
                    Button(L("Adı değiştir", "Rename"), systemImage: "square.and.pencil") { edit(preset.id) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.blue)
                        .offset(y: -1.5) // the pencil tip sticks out upward, making the box look low
                        .help(L("Adı değiştir", "Rename"))
                }
                Spacer()
                if model.drafts[preset.id] != nil {
                    Button { cancel(preset.id) } label: {
                        Label(L("Vazgeç", "Cancel"), systemImage: "xmark")
                    }
                    .buttonStyle(TintButton(color: .red))
                    .help(L("Değişiklikleri at", "Discard changes"))
                    Button { save(preset.id) } label: {
                        HStack(spacing: 6) {
                            Floppy().fill(style: FillStyle(eoFill: true)).frame(width: 13, height: 13)
                            Text(L("Kaydet", "Save"))
                        }
                    }
                    .buttonStyle(TintButton(color: .blue))
                    .help(L("Kaydet ve uygula", "Save and apply"))
                }
            }
            // Don't let the title jump when buttons appear.
            .frame(height: 30)
            // Nothing to choose on a Mac without a palm sensor.
            if !model.palms.isEmpty || preset.usesPalm {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape.fill").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Sıcaklık sensörü", "Temperature sensor")).font(.callout.weight(.semibold))
                        Text(L("Bu presette fan hızı seçtiğin sensöre göre ayarlanır.", "In this preset, fan speed follows the sensor you choose."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Picker(L("Sıcaklık sensörü", "Temperature sensor"), selection: Binding(
                    get: { binding.wrappedValue.usesPalm },
                    set: { palm in
                        guard palm != binding.wrappedValue.usesPalm else { return }
                        // The scales differ a lot, so the curve changes with the sensor.
                        var new = binding.wrappedValue
                        new.palm = palm
                        let known = [model.presets[i], new.original].compactMap { $0 }.first { $0.usesPalm == palm }
                        new.points = (known ?? (palm ? Preset.coolHands : Preset.defaults[0])).points
                        binding.wrappedValue = new
                    })) {
                    Text("CPU").tag(false)
                    Text(L("Bilek desteği", "Palm rest")).tag(true)
                }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(10)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            }
            curve(preset)
            Text(L("Noktaları grafikte sürükleyebilirsin.", "You can drag the points on the chart."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { renaming = nil }
        Card {
            Text(L("Şu sıcaklıkta → fan şu kadar", "At this temperature → fan speed")).font(.headline)
            ForEach(binding.points) { $point in
                HStack {
                    Stepper("\(Int(point.temp))°C", value: $point.temp, in: 0...100, step: preset.usesPalm ? 1 : 5)
                        .frame(width: 90, alignment: .leading)
                    let floor = preset.usesPalm ? 0 : model.floorPercent(at: point.temp)
                    Slider(value: Binding(get: { max(point.percent, floor) }, set: { point.percent = max($0, floor) }), in: 0...100)
                        .overlay {
                            // Locked area: only up to the left edge of the knob.
                            if floor > 0 {
                                GeometryReader { geo in
                                    Capsule().fill(.purple)
                                        .frame(width: max((geo.size.width - 20) * floor / 100 - 1, 0), height: 6)
                                        .frame(maxHeight: .infinity)
                                }
                                .allowsHitTesting(false)
                            }
                        }
                        .help(floor > 0 ? L("Alt sınır: \(pct(floor))", "Minimum: \(pct(floor))") : "")
                    Text(pct(max(point.percent, floor))).monospacedDigit().frame(width: 44)
                    Button(L("Noktayı sil", "Delete point"), systemImage: "minus.circle.fill") {
                        let id = point.id
                        binding.wrappedValue.points.removeAll { $0.id == id }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    .disabled(preset.points.count < 2)
                }
            }
            HStack {
                Button(L("Nokta ekle", "Add point"), systemImage: "plus") {
                    let top = preset.points.map(\.temp).max() ?? 55
                    binding.wrappedValue.points.append(Point(temp: min(top + (preset.usesPalm ? 1 : 5), 100), percent: 100))
                }
                Spacer()
                if let original = preset.original, !preset.matches(original) {
                    Button(L("Varsayılana dön", "Reset to default"), systemImage: "arrow.counterclockwise") { reset(preset.id) }
                }
            }
            .buttonStyle(PillButton(filled: false))
            Text(model.floorOff
                 ? L("Alt sınır kapalı (Ayarlar). 95°C üstünde yine tam hız.", "Minimum is off (Settings). Above 95°C it is still full speed.")
                 : L("Güvenlik: CPU 70°C'yi geçerse fanlar preset'ten bağımsız hızlanır; 95°C üstünde her zaman tam hız.", "Safety: above 70°C the CPU speeds up the fans regardless of the preset; above 95°C it is always full speed."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func curve(_ preset: Preset) -> some View {
        let range: ClosedRange<Double> = preset.usesPalm ? 25...45 : 30...100
        let current = preset.usesPalm ? model.palms.map(\.value).max() ?? 0 : model.temp
        return Chart {
            ForEach(Array(stride(from: range.lowerBound, through: range.upperBound, by: 0.5)), id: \.self) { t in
                AreaMark(x: .value("Sıcaklık", t), y: .value("Fan", shown(preset, t)), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.3), .blue.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Sıcaklık", t), y: .value("Fan", shown(preset, t)))
                    .lineStyle(StrokeStyle(lineWidth: 3))
            }
            // Safety floor: the fan can't go into this area.
            if !preset.usesPalm && !model.floorOff {
                PointMark(x: .value("Sıcaklık", 89), y: .value("Fan", 42))
                    .opacity(0)
                    .annotation(position: .overlay) {
                        Label(L("Alt sınır", "Minimum"), systemImage: "lock.fill")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.purple).fixedSize()
                    }
            } else if preset.usesPalm && model.floorPercent(at: model.temp) > 0 {
                // On a palm curve the floor depends on chip temperature; show its current value.
                RectangleMark(yStart: .value("Fan", 0), yEnd: .value("Fan", model.floorPercent(at: model.temp)))
                    .foregroundStyle(.clear)
                    .annotation(position: .overlay, alignment: .center) {
                        Label(L("Alt sınır (CPU sıcak)", "Minimum (CPU hot)"), systemImage: "lock.fill")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.purple).padding(4).fixedSize()
                    }
            }
            ForEach(preset.points.filter { range.contains($0.temp) }) { p in
                PointMark(x: .value("Sıcaklık", p.temp), y: .value("Fan", shown(preset, p.temp, p.percent)))
                    .symbolSize(p.id == (dragged ?? pointed) ? 320 : overChart ? 170 : 90)
            }
            RuleMark(x: .value("Şimdi", min(max(current, range.lowerBound), range.upperBound)))
                .foregroundStyle(.orange)
                .annotation(position: .overlay, alignment: .topLeading) {
                    Text(L("Şimdi \(Int(current))°", "Now \(Int(current))°")).font(.caption2).foregroundStyle(.orange).padding(.leading, 3).fixedSize()
                }
        }
        .chartXScale(domain: range)
        .chartYScale(domain: 0...105)
        .chartXAxisLabel(preset.usesPalm ? L("Bilek desteği °C", "Palm rest °C") : "CPU °C")
        .chartYAxisLabel("fan %")
        .chartBackground { proxy in
            floorZone(preset, range, proxy)
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .pointerStyle(dragged != nil ? .grabActive : pointed != nil ? .grabIdle : nil)
                    .onContinuousHover { phase in
                        if case .active(let at) = phase {
                            overChart = true
                            pointed = point(near: at, in: preset, proxy, geo)
                        } else {
                            overChart = false
                            pointed = nil
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag(preset.id, $0, proxy, geo) }
                        .onEnded { _ in dragged = nil })
            }
        }
        .frame(height: 220)
    }

    /// Locked minimum area: faint purple fill.
    private func floorZone(_ preset: Preset, _ range: ClosedRange<Double>, _ proxy: ChartProxy) -> some View {
        // On a palm curve the floor is a flat line based on the current chip temperature.
        let palmFloor = model.floorPercent(at: model.temp)
        let edge: [(Double, Double)] = preset.usesPalm
            ? [(range.lowerBound, palmFloor), (range.upperBound, palmFloor)]
            : stride(from: Preset.chipGuard.points[0].temp, through: range.upperBound, by: 0.5).map { ($0, model.floorPercent(at: $0)) }
        let off = model.floorOff
        return GeometryReader { geo in
            Canvas { context, size in
                guard !off, edge.contains(where: { $0.1 > 0 }), let anchor = proxy.plotFrame,
                      let first = edge.first, let last = edge.last,
                      let base = proxy.position(forY: 0.0),
                      let start = proxy.position(forX: first.0), let end = proxy.position(forX: last.0) else { return }
                let origin = geo[anchor].origin
                var zone = Path()
                zone.move(to: CGPoint(x: origin.x + start, y: origin.y + base))
                for (t, p) in edge {
                    guard let x = proxy.position(forX: t), let y = proxy.position(forY: p) else { continue }
                    zone.addLine(to: CGPoint(x: origin.x + x, y: origin.y + y))
                }
                zone.addLine(to: CGPoint(x: origin.x + end, y: origin.y + base))
                zone.closeSubpath()
                context.fill(zone, with: .color(.purple.opacity(0.22)))
                var top = Path()
                top.addLines(edge.compactMap { t, p in
                    guard let x = proxy.position(forX: t), let y = proxy.position(forY: p) else { return nil }
                    return CGPoint(x: origin.x + x, y: origin.y + y)
                })
                context.stroke(top, with: .color(.purple), lineWidth: 1.5)
            }
        }
    }

    /// Value with the floor applied; on palm presets the floor isn't tied to the temperature axis.
    private func shown(_ preset: Preset, _ temp: Double, _ percent: Double? = nil) -> Double {
        max(percent ?? preset.percent(at: temp), preset.usesPalm ? 0 : model.floorPercent(at: temp))
    }

    /// The point close enough to grab.
    private func point(near location: CGPoint, in preset: Preset, _ proxy: ChartProxy, _ geo: GeometryProxy) -> UUID? {
        guard let frame = proxy.plotFrame else { return nil }
        let origin = geo[frame].origin
        let at = CGPoint(x: location.x - origin.x, y: location.y - origin.y)
        let range: ClosedRange<Double> = preset.usesPalm ? 25...45 : 30...100
        let near = preset.points.filter { range.contains($0.temp) }.compactMap { p -> (UUID, CGFloat)? in
            guard let x = proxy.position(forX: p.temp), let y = proxy.position(forY: shown(preset, p.temp, p.percent)) else { return nil }
            return (p.id, hypot(x - at.x, y - at.y))
        }.min { $0.1 < $1.1 }
        return near.flatMap { $0.1 < 18 ? $0.0 : nil }
    }

    /// Grabs the point near the press and drags its temperature and fan value.
    private func drag(_ id: UUID, _ value: DragGesture.Value, _ proxy: ChartProxy, _ geo: GeometryProxy) {
        guard let i = model.presets.firstIndex(where: { $0.id == id }), let frame = proxy.plotFrame else { return }
        let preset = draft(i)
        let origin = geo[frame].origin
        let range: ClosedRange<Double> = preset.wrappedValue.usesPalm ? 25...45 : 30...100
        if dragged == nil {
            guard let near = point(near: value.startLocation, in: preset.wrappedValue, proxy, geo) else { return }
            dragged = near
        }
        guard let j = preset.wrappedValue.points.firstIndex(where: { $0.id == dragged }),
              let temp: Double = proxy.value(atX: value.location.x - origin.x),
              let percent: Double = proxy.value(atY: value.location.y - origin.y) else { return }
        preset.wrappedValue.points[j].temp = min(max(temp.rounded(), range.lowerBound), range.upperBound)
        preset.wrappedValue.points[j].percent = shown(preset.wrappedValue, preset.wrappedValue.points[j].temp, min(max(percent.rounded(), 0), 100))
    }
}

struct Sparkline: Shape {
    let preset: Preset

    func path(in rect: CGRect) -> Path {
        let range: ClosedRange<Double> = preset.usesPalm ? 28...44 : 35...95
        var path = Path()
        for i in 0...40 {
            let t = range.lowerBound + (range.upperBound - range.lowerBound) * Double(i) / 40
            let point = CGPoint(x: rect.minX + rect.width * Double(i) / 40,
                                y: rect.maxY - rect.height * preset.percent(at: t) / 100)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

// MARK: - Update bubble

/// Under the menu bar icon: a new version to install, or one just installed.
struct UpdateBubble: View {
    @ObservedObject private var updater = Updater.shared
    let updated: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            if !updated {
                Button(L("Güncelle", "Update")) { Task { await updater.install(manual: true) } }.buttonStyle(PillButton())
                    .disabled(updater.status == .installing)
            }
            Button(L("Kapat", "Close"), systemImage: "xmark", action: close)
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(14)
        .fixedSize()
    }

    private var title: String {
        if updated { return L("Sürüm \(updater.version) kuruldu", "Updated to version \(updater.version)") }
        return switch updater.status {
        case .installing: L("Güncelleniyor…", "Updating…")
        case .failed: L("Güncellenemedi", "Update failed")
        default: L("Yeni sürüm: \(updater.latest ?? "")", "New version: \(updater.latest ?? "")")
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var model: Model
    @ObservedObject private var updater = Updater.shared
    @AppStorage("showOnLaunch") private var showOnLaunch = false
    @State private var removing = false
    @State private var disabling = false
    @AppStorage("backdrop") private var backdrop = Backdrop.night

    var body: some View {
        Card {
            row("power", L("Mac açılınca Lifinly Fan Control de açılsın", "Open Lifinly Fan Control at login")) {
                Toggle("", isOn: Binding(get: { model.loginItem }, set: { model.setLoginItem($0) })).toggleStyle(.switch).labelsHidden()
            }
            Divider()
            row("macwindow", L("Uygulama açılınca bu pencereyi göster", "Show this window when the app starts")) {
                Toggle("", isOn: $showOnLaunch).toggleStyle(.switch).labelsHidden()
            }
            Divider()
            row("globe", L("Dil", "Language"), stacks: true) {
                Picker("", selection: $model.language) {
                    ForEach(Language.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
        }
        Card {
            row("arrow.triangle.2.circlepath", L("Otomatik güncelle", "Update automatically")) {
                Toggle("", isOn: $updater.automatic).toggleStyle(.switch).labelsHidden()
            }
            Divider()
            row("shippingbox", L("Sürüm \(updater.version)", "Version \(updater.version)"), subtitle: lastCheckText, stacks: true) {
                if updater.status == .current {
                    Label(updateStatus, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text(updateStatus).foregroundStyle(.secondary)
                }
                if updater.latest != nil {
                    Button(L("Güncelle", "Update")) { Task { await updater.install(manual: true) } }.buttonStyle(PillButton())
                        .disabled(updater.status == .installing)
                } else {
                    Button(L("Şimdi denetle", "Check now")) { Task { await updater.check() } }.buttonStyle(PillButton())
                        .disabled(updater.status == .checking)
                }
            }
        }
        Card {
            row("menubar.rectangle", L("Menü çubuğu", "Menu bar")) { EmptyView() }
            menuPicker(L("1. çubuk", "Bar 1"), \.bar1)
            menuPicker(L("2. çubuk", "Bar 2"), \.bar2)
            menuPicker(L("Üst yazı", "Top text"), \.top)
            menuPicker(L("Alt yazı", "Bottom text"), \.bottom)
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Simüle et", "Simulate")).font(.headline)
                Text(L("Bu denemeler yalnızca görünümü gösterir: CPU yükünü artırmaz, Mac'i ısıtmaz, fanları etkilemez.",
                       "These only preview the look: they don't raise CPU load, heat your Mac or affect the fans."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
            row("thermometer.high", L("Kısılma uyarısını dene", "Try the throttling warning"), stacks: true) {
                Segments(selection: $model.simulatedThermal, items: [(ProcessInfo.ThermalState?.none, L("Kapalı", "Off")),
                                                                    (.some(.fair), L("Hafif", "Light")),
                                                                    (.some(.serious), L("Ciddi", "Heavy"))])
                    .fixedSize()
            }
            row("cpu", L("CPU yükü rengini dene", "Try the CPU load color")) {
                Button(model.simulatedCPU.map { pct($0) } ?? L("Artışı canlandır", "Animate rise")) { model.simulateLoad() }
                    .buttonStyle(PillButton())
            }
        }
        Card {
            row("paintpalette", L("Arka plan", "Background")) { Text(backdrop.title).foregroundStyle(.secondary) }
            FlowGrid(minWidth: 64, maxColumns: Backdrop.allCases.count) {
                ForEach(Backdrop.allCases, id: \.self) { b in
                    Button { backdrop = b } label: {
                        RoundedRectangle(cornerRadius: 10).fill(.background)
                            .overlay(RoundedRectangle(cornerRadius: 10).fill(b.gradient))
                            .overlay(RoundedRectangle(cornerRadius: 10).fill(b.gradient))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(backdrop == b ? Color.accentColor : .primary.opacity(0.15), lineWidth: backdrop == b ? 2 : 1))
                            .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    .help(b.title)
                    .accessibilityLabel(b.title)
                }
            }
        }
        Card {
            row("thermometer.high", L("Güvenlik alt sınırı", "Safety minimum")) {
                Toggle("", isOn: Binding(get: { !model.floorOff }, set: { on in
                    if on { model.floorOff = false } else { disabling = true }
                })).toggleStyle(.switch).labelsHidden()
            }
            Text(L("CPU 70°C'yi geçince preset ne derse desin fanları hızlandırır.", "Above 70°C on the CPU, speeds up the fans whatever the preset says."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .alert(L("⚠️ Emin misin?", "⚠️ Are you sure?"), isPresented: $disabling) {
            Button(L("Riski alıyorum, kapat", "I accept the risk, turn off"), role: .destructive) { model.floorOff = true }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Alt sınır kapanırsa Mac ısınırken fanlar en düşük devirde kalabilir. İşlemci aşırı ısınır, Mac yavaşlar, aniden kapanabilir ve kaydetmediğin işler gidebilir. Uzun vadede pil ve diğer parçalar da zarar görebilir. Sorumluluk sende.",
                   "With the minimum off, the fans may stay at their lowest speed while your Mac heats up. The processor can overheat, the Mac can slow down or shut off suddenly, and unsaved work can be lost. Over time the battery and other parts may suffer. It’s on you."))
        }
        Card {
            row("lock.shield", L("Fan yardımcısı", "Fan helper"), stacks: true) {
                let installed = FileManager.default.fileExists(atPath: helperSocket)
                Text(model.helperOK ? L("Kurulu ve çalışıyor", "Installed and running") : installed ? L("Çalışmıyor", "Not working") : L("Kurulu değil", "Not installed")).foregroundStyle(model.helperOK ? .green : .orange)
                if !model.helperOK {
                    Button(installed ? L("Yeniden kur", "Reinstall") : L("Kur", "Install")) { model.installHelper() }.buttonStyle(PillButton())
                }
                if installed {
                    Button(L("Yardımcıyı kaldır", "Remove helper"), systemImage: "trash") { removing = true }
                        .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .help(L("Yardımcıyı kaldır", "Remove helper"))
                }
            }
        }
        .confirmationDialog(L("Fan yardımcısı kaldırılsın mı?", "Remove the fan helper?"), isPresented: $removing) {
            Button(L("Kaldır", "Remove"), role: .destructive) { model.uninstallHelper() }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Yardımcı kaldırılırsa Lifinly Fan Control fanları yönetemez; presetler çalışmaz ve fanlar macOS'a kalır. Sıcaklıklar görünmeye devam eder. İstediğin zaman yeniden kurabilirsin.",
                   "Without the helper, Lifinly Fan Control can’t control the fans: presets stop working and macOS manages the fans. Temperatures are still shown. You can reinstall it any time."))
        }
        about
    }

    private var lastCheckText: String? {
        guard let date = updater.lastCheck else { return nil }
        let time = date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: isTurkish ? "tr_TR" : "en_US")))
        return L("Son denetim: \(time)", "Last checked: \(time)")
    }

    private var updateStatus: String {
        switch updater.status {
        case .idle: ""
        case .checking: L("Denetleniyor…", "Checking…")
        case .current: L("Güncel", "Up to date")
        case .available: L("Yeni sürüm: \(updater.latest ?? "")", "New version: \(updater.latest ?? "")")
        case .installing: L("Güncelleniyor…", "Updating…")
        case .failed: L("Güncellenemedi", "Update failed")
        }
    }

    /// Website and the other Lifinly apps.
    private var about: some View {
        let site = URL(string: L("https://lifinly.com/tr/", "https://lifinly.com/"))!
        return Card {
            row("info.circle", L("Hakkında", "About")) { Link("lifinly.com", destination: site) }
            Divider()
            row("calendar", "Lifinly Calendar") { Link(L("İncele", "View"), destination: site) }
            row("keyboard", "Lifinly Keys") { Link(L("İncele", "View"), destination: site) }
        }
    }

    private func menuPicker(_ title: String, _ key: WritableKeyPath<MenuBarLayout, Metric>) -> some View {
        HStack(spacing: 12) {
            partIcon(key)
            Text(title)
            Spacer()
            Picker(title, selection: $model.menuBar[dynamicMember: key]) {
                ForEach(Metric.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
        }
    }

    /// Small drawing of the menu bar icon; the configured part is colored.
    private func partIcon(_ key: WritableKeyPath<MenuBarLayout, Metric>) -> some View {
        let parts: [WritableKeyPath<MenuBarLayout, Metric>] = [\.bar1, \.bar2, \.top, \.bottom]
        func fill(_ i: Int) -> Color { parts[i] == key ? .cyan : .primary.opacity(0.25) }
        return HStack(spacing: 2) {
            Capsule().fill(fill(0)).frame(width: 4, height: 16)
            Capsule().fill(fill(1)).frame(width: 4, height: 16)
            VStack(spacing: 3) {
                Capsule().fill(fill(2)).frame(width: 10, height: 5)
                Capsule().fill(fill(3)).frame(width: 10, height: 5)
            }
            .padding(.leading, 1)
        }
        .frame(width: 28, height: 28)
        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    /// stacks: wide controls that don't fit move below the title; small switches stay right.
    @ViewBuilder private func row<C: View>(_ icon: String, _ title: String, subtitle: String? = nil, stacks: Bool = false, @ViewBuilder control: () -> C) -> some View {
        let badge = Image(systemName: icon).foregroundStyle(.white).frame(width: 28, height: 28)
            .background(brand, in: RoundedRectangle(cornerRadius: 8))
        let content = control()
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }
        let wide = HStack(spacing: 12) {
            badge
            label
            Spacer()
            content
        }
        if stacks {
            ViewThatFits(in: .horizontal) {
                wide
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) { badge; label }
                    HStack(spacing: 12) { content }.padding(.leading, 40)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            wide
        }
    }
}
