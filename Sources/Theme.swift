import SwiftUI

/// Draws the shared Lifinly themes (`LifinlyThemes.swift`) the way Lifinly Calendar does.

private func nsColor(_ hex: UInt32, _ alpha: Double) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Color that follows light / dark mode.
private func dyn(_ light: UInt32, _ dark: UInt32, alpha: Double = 1) -> Color {
    Color(nsColor: NSColor(name: nil) {
        nsColor($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha)
    })
}

private func color(_ p: LifinlyTheme.Pair) -> Color { dyn(p.light, p.dark, alpha: p.alpha) }

/// Light and dark shadows of the raised themes.
private let neuShade = (light: dyn(0xFFFFFF, 0x444953, alpha: 0.95), dark: dyn(0xA6AAB8, 0x000000, alpha: 0.6))
private let embossShade = (light: dyn(0xFFFFFF, 0x3A3F47, alpha: 0.9), dark: dyn(0xA3B1C6, 0x000000, alpha: 0.55))

/// Surface lifted by a light and a dark shadow, or pressed into the ground.
private func raised(_ fill: Color, _ shade: (light: Color, dark: Color), sunken: Bool = false) -> AnyShapeStyle {
    sunken
        ? AnyShapeStyle(fill.shadow(.inner(color: shade.dark, radius: 3, x: 2, y: 2))
            .shadow(.inner(color: shade.light, radius: 3, x: -2, y: -2)))
        : AnyShapeStyle(fill.shadow(.drop(color: shade.dark, radius: 2.4, x: 2, y: 2))
            .shadow(.drop(color: shade.light, radius: 2, x: -1.6, y: -1.6)))
}

/// The chosen theme, stored by id.
struct Backdrop: RawRepresentable, Hashable, CaseIterable {
    /// A theme's colors, built once: a new dynamic color on every draw would force redraws.
    private struct Palette {
        let tr: String, en: String
        let style: LifinlyTheme.Style
        let ground: [Color], surface: Color
        /// Accent for text and thread, and the fill behind white text.
        let accent: (text: Color, fill: Color)
    }

    /// Fan Control's first background, on trial outside the shared list: translucent blues over the window color.
    private static let night = Palette(
        tr: "Gece", en: "Night", style: .outline,
        ground: [0x3B5BDB, 0x22306E, 0x0B1026].map { dyn($0, $0, alpha: 0.38) },
        surface: .primary.opacity(0.055), accent: (dyn(0x3B5BDB, 0x8EA5FF), dyn(0x3B5BDB, 0x4C6EF5)))

    private static let palettes = Dictionary(uniqueKeysWithValues: LifinlyTheme.all.map { t in
        (t.id, Palette(tr: t.tr, en: t.en, style: t.style,
                       ground: [color(t.background), color(t.gradientEnd ?? t.background)], surface: color(t.surface),
                       accent: (color(t.accent), color(t.fill ?? t.accent))))
    }).merging(["night": night]) { shared, _ in shared }

    /// Names saved by 1.1 versions, which had their own list.
    private static let old = ["Gece": "night", "Okyanus": "ocean", "Mor": "lavender", "Gün batımı": "sunset",
                              "Gül": "lavender", "Sade": "classic", "Mat": "classic", "Mat Cam": "frost",
                              "Cam": "glass", "Deri": "leather", "Yıldızlı Gece": "starry",
                              "emboss": "neumorph"]

    static let allCases = (["night"] + LifinlyTheme.all.map(\.id)).compactMap { Backdrop(rawValue: $0) }
    static let standard = allCases[0]

    let rawValue: String

    init?(rawValue: String) {
        let id = Self.old[rawValue] ?? rawValue
        guard Self.palettes[id] != nil else { return nil }
        self.rawValue = id
    }

    private var palette: Palette { Self.palettes[rawValue]! }
    var title: String { L(palette.tr, palette.en) }
    var style: LifinlyTheme.Style { palette.style }
    var surface: Color { palette.surface }
    var accent: (text: Color, fill: Color) { palette.accent }

    var gradient: LinearGradient {
        LinearGradient(colors: palette.ground, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Window background: the gradient plus the theme's texture.
    var ground: some View {
        Rectangle().fill(gradient).overlay {
            if style == .leather { Rectangle().fill(Leather.ground) }
            else if rawValue == "starry" { Stars() }
        }
    }
}

/// Card background in the chosen theme.
struct CardFace: View {
    let theme: Backdrop
    var radius: CGFloat = 18
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    var body: some View {
        let surface = theme.surface
        switch theme.style {
        case .leather: leather(surface)
        case .frost:
            shape.fill(surface.opacity(0.75))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.15)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
        case .neu: shape.fill(raised(surface, neuShade))
        case .soft: shape.fill(raised(surface, embossShade))
        case .solid, .tinted: shape.fill(surface)
        case .glass, .outline: shape.fill(surface).overlay(shape.strokeBorder(.primary.opacity(0.12)))
        case .neon: shape.fill(surface).overlay(shape.strokeBorder(theme.accent.text.opacity(0.4)))
        }
    }

    /// Napa surface with a stitched groove.
    private func leather(_ surface: Color) -> some View {
        shape.fill(surface)
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
            .overlay {
                Canvas { c, size in
                    let r = CGRect(origin: .zero, size: size), face = shape.path(in: r)
                    c.fill(face, with: .tiledImage(Leather.fine))
                    let seam = shape.inset(by: 5).path(in: r)
                    func line(_ y: CGFloat, _ color: Color, _ style: StrokeStyle) {
                        c.stroke(seam.offsetBy(dx: 0, dy: y), with: .color(color), style: style)
                    }
                    let groove = StrokeStyle(lineWidth: 2.2)
                    let stitch = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3])
                    line(0.5, .white.opacity(0.22), groove)
                    line(0, .black.opacity(0.2), groove)
                    line(0.6, .black.opacity(0.4), stitch)
                    line(0, dyn(0x8A4A1C, 0xFFD3A1), stitch)
                }
            }
    }
}

/// Button surface, as in the calendar: stitched leather, otherwise a flat fill with a thin lit edge.
struct ButtonFace<S: InsettableShape>: View {
    let theme: Backdrop
    let shape: S
    /// Colored button; the theme's surface when nil.
    var tint: Color? = nil
    var hover = false
    var pressed = false
    /// Sunken track of a segmented control.
    var well = false
    /// Thinner stitches for small buttons.
    var small = false

    var body: some View {
        if theme.style == .leather {
            leather(tint ?? theme.surface)
        } else if theme.style == .neu {
            shape.fill(raised(tint ?? theme.surface, neuShade, sunken: pressed || well))
                .overlay(shape.fill(.primary.opacity(hover ? 0.06 : 0)))
        } else {
            shape.fill(tint ?? .primary.opacity(0.07))
                .overlay(shape.fill(pressed ? Color.black.opacity(0.25) : .primary.opacity(hover ? 0.14 : 0)))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(hover || pressed ? 0.6 : 0.28),
                                                                    .white.opacity(hover || pressed ? 0.25 : 0.06)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
        }
    }

    private func leather(_ fill: Color) -> some View {
        let thread = tint == nil ? theme.accent.text : .white
        return shape.fill(fill)
            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
            .overlay {
                Canvas { c, size in
                    let r = CGRect(origin: .zero, size: size), face = shape.path(in: r)
                    let bottom = CGPoint(x: 0, y: size.height)
                    func shade(_ colors: [Color]) {
                        c.fill(face, with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: bottom))
                    }
                    c.fill(face, with: .tiledImage(Leather.fine))
                    shade([.white.opacity(0.14), .clear, .black.opacity(0.1)])
                    if pressed || well {
                        shade([.black.opacity(0.34), .black.opacity(0.16)])
                        c.stroke(shape.inset(by: 0.75).path(in: r), with: .color(.black.opacity(0.2)), lineWidth: 1.5)
                    } else if hover {
                        c.fill(face, with: .color(.white.opacity(0.1)))
                    }
                    guard !well else { return }
                    let k: CGFloat = small ? 0.6 : 1
                    let seam = shape.inset(by: small ? 1.6 : 3).path(in: r)
                    func line(_ y: CGFloat, _ color: Color, _ style: StrokeStyle) {
                        c.stroke(seam.offsetBy(dx: 0, dy: y * k), with: .color(color), style: style)
                    }
                    func stitch(_ width: CGFloat) -> StrokeStyle {
                        StrokeStyle(lineWidth: width * k, lineCap: .round, dash: [4 * k, 3 * k])
                    }
                    let groove = StrokeStyle(lineWidth: 2.2 * k)
                    line(0.5, .white.opacity(0.22), groove)
                    line(0, .black.opacity(0.2), groove)
                    line(0.6, .black.opacity(0.4), stitch(1.5))
                    line(0, thread, stitch(1.5))
                    line(-0.3, .white.opacity(0.6), stitch(0.5))
                }
            }
    }
}

/// Fixed pseudo-random stars.
private struct Stars: View {
    private static func random(_ i: Int) -> CGFloat {
        var z = UInt64(i + 1) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(1 << 53)
    }

    var body: some View {
        let color = dyn(0x6A5AE0, 0xFFFFFF)
        Canvas { c, size in
            for i in 0..<min(400, Int(size.width * size.height * 0.6 * 46 / 77_280)) {
                let r: CGFloat = i % 5 == 0 ? 1.5 : 0.9
                let at = CGRect(x: size.width * Self.random(i * 2) - r, y: size.height * Self.random(i * 2 + 1) - r, width: 2 * r, height: 2 * r)
                c.fill(Path(ellipseIn: at), with: .color(color.opacity((i % 3 == 0 ? 0.5 : 0.25) * 0.7)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum Leather {
    static let fine = image(grain: 96, relief: 0.07, crease: 0.02)
    /// Coarser tile for the window: the fine one looks flat on a large area.
    static let ground = ImagePaint(image: image(grain: 44, relief: 0.13, crease: 0.05), scale: 1)

    private static func image(grain: Int, relief: Double, crease: Double) -> Image {
        nappa(points: 192, scale: 2, grain: grain, relief: relief, crease: crease)
            .map { Image(decorative: $0, scale: 2) } ?? Image(nsImage: NSImage())
    }

    /// grain: karo başına kırışık hücresi (az = iri), relief: kabartının ışığı, crease: kırışık içinin koyuluğu
    private static func nappa(points: Int, scale: Int, grain: Int, relief: Double, crease: Double) -> CGImage? {
        let px = points * scale
        var seed: UInt64 = 7
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            var v = seed; v ^= v >> 33; v = v &* 0xff51afd7ed558ccd; v ^= v >> 33
            return Double(v >> 40) / Double(1 << 24)
        }
        // Kenarları birleşen yumuşak gürültü (-1...1); n = karo başına dalga
        func noise(_ n: Int) -> [Double] {
            let grid = (0..<n * n).map { _ in rnd() * 2 - 1 }
            var out = [Double](repeating: 0, count: px * px)
            for y in 0..<px { for x in 0..<px {
                let u = Double(x) * Double(n) / Double(px), v = Double(y) * Double(n) / Double(px)
                let i = Int(u), j = Int(v), a = u - Double(i), b = v - Double(j)
                let s = a * a * (3 - 2 * a), t = b * b * (3 - 2 * b), i1 = (i + 1) % n, j1 = (j + 1) % n
                let top = grid[j * n + i] * (1 - s) + grid[j * n + i1] * s
                let bottom = grid[j1 * n + i] * (1 - s) + grid[j1 * n + i1] * s
                out[y * px + x] = top * (1 - t) + bottom * t
            } }
            return out
        }
        // Kırışık ağı: hücre sınırları eğilip bükülür (tek tek nokta gibi durmasın)
        func creases(_ n: Int, bend: Double, width: Double) -> [Double] {
            let seeds = (0..<n * n).map { _ in (x: rnd(), y: rnd()) }
            let wx = noise(n / 2), wy = noise(n / 2)
            let cell = Double(px) / Double(n)
            var out = [Double](repeating: 0, count: px * px)
            for y in 0..<px { for x in 0..<px {
                let o = y * px + x
                let u = Double(x) / cell + wx[o] * bend, v = Double(y) / cell + wy[o] * bend
                let cx = Int(u.rounded(.down)), cy = Int(v.rounded(.down))
                var f1 = 9.0, f2 = 9.0
                for j in cy - 2...cy + 2 { for i in cx - 2...cx + 2 {
                    let s = seeds[((j + n) % n) * n + (i + n) % n]
                    let dx = Double(i) + s.x - u, dy = Double(j) + s.y - v
                    let d = (dx * dx + dy * dy).squareRoot()
                    if d < f1 { f2 = f1; f1 = d } else if d < f2 { f2 = d }
                } }
                let e = min(1, (f2 - f1) / width)
                out[o] = 1 - e * e * (3 - 2 * e)
            } }
            return out
        }
        let fine = creases(grain, bend: 0.4, width: 0.5), swell = noise(24)
        let height = (0..<px * px).map { swell[$0] * 0.25 - fine[$0] * 0.5 }
        var out = [UInt8](repeating: 0, count: px * px * 4)
        for y in 0..<px { for x in 0..<px {
            func h(_ i: Int, _ j: Int) -> Double { height[((j + px) % px) * px + (i + px) % px] }
            // Işık sol üstten; kırışıkların içi hafif koyu
            let o = y * px + x
            let slope = h(x + 1, y) - h(x - 1, y) + h(x, y + 1) - h(x, y - 1)
            let light = slope * relief - fine[o] * crease
            let a = UInt8(min(0.28, abs(light)) * 255)
            out[o * 4 + 3] = a
            if light > 0 { for k in 0..<3 { out[o * 4 + k] = a } }
        } }
        guard let data = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: px * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
