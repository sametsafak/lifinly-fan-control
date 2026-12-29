import SwiftUI

// The theme list shared by the Lifinly apps.
// Source: ~/Projects/LifinlyThemes/LifinlyThemes.swift. The copies inside the apps are
// overwritten by their build scripts, so edit the source only.

/// One theme: colors as light / dark hex values and the style its surfaces are drawn in.
struct LifinlyTheme: Identifiable {
    /// How surfaces are drawn. A new style needs drawing code in every app.
    enum Style { case solid, tinted, outline, soft, neon, glass, neu, frost, leather }

    struct Pair {
        let light: UInt32, dark: UInt32
        var alpha: Double = 1
    }

    let id: String
    /// Turkish and English names.
    let tr: String, en: String
    let style: Style
    let background: Pair
    /// The ground fades from `background` to this color.
    var gradientEnd: Pair? = nil
    let surface: Pair
    let accent: Pair
    /// Fill behind white text, when the accent itself is too light for it.
    var fill: Pair? = nil
    /// Saturation multiplier and brightness range for calendar colors.
    let saturation: Double
    let brightness: ClosedRange<Double>

    static let all: [LifinlyTheme] = [
        // TickTick-like matte boxes on a flat ground
        LifinlyTheme(id: "classic", tr: "Klasik", en: "Classic", style: .solid,
                     background: Pair(light: 0xE8ECF1, dark: 0x262A31),
                     surface: Pair(light: 0xFFFFFF, dark: 0x2C3038),
                     accent: Pair(light: 0x2F7FE8, dark: 0x4F9EFF),
                     saturation: 0.72, brightness: 0.55...0.61),
        // Neumorphism: the box has the ground's color, only light and shadow shape it
        LifinlyTheme(id: "neumorph", tr: "Neumorfizm", en: "Neumorphism", style: .neu,
                     background: Pair(light: 0xEBECF0, dark: 0x2B2E35),
                     surface: Pair(light: 0xEBECF0, dark: 0x2B2E35),
                     accent: Pair(light: 0x4C6FFF, dark: 0x8AA4FF),
                     saturation: 0.85, brightness: 0.5...0.75),
        LifinlyTheme(id: "frost", tr: "Mat Cam", en: "Frosted Glass", style: .frost,
                     background: Pair(light: 0xFCFDFF, dark: 0x3E4858),
                     gradientEnd: Pair(light: 0xD3E4F8, dark: 0x262C37),
                     surface: Pair(light: 0xFFFFFF, dark: 0x4B586B),
                     accent: Pair(light: 0x1E8FD5, dark: 0x6CC4F5),
                     saturation: 0.85, brightness: 0.65...0.95),
        // Napa leather, stitched
        LifinlyTheme(id: "leather", tr: "Deri", en: "Leather", style: .leather,
                     background: Pair(light: 0xDB8547, dark: 0x733B14),
                     gradientEnd: Pair(light: 0xC8702F, dark: 0x4A270D),
                     surface: Pair(light: 0xFCE8CC, dark: 0x944E1A),
                     accent: Pair(light: 0x5E2206, dark: 0xFFD3A1),
                     fill: Pair(light: 0x5E2206, dark: 0xC8501E),
                     saturation: 0.9, brightness: 0.5...0.75),
        // Starry blue-purple night; dawn colors in light mode
        LifinlyTheme(id: "starry", tr: "Yıldızlı Gece", en: "Starry Night", style: .glass,
                     background: Pair(light: 0xE2EDFC, dark: 0x1F3B5E),
                     gradientEnd: Pair(light: 0xEFE3FA, dark: 0x0F1C30),
                     surface: Pair(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.12),
                     accent: Pair(light: 0x6A5AE0, dark: 0xB79BFF),
                     fill: Pair(light: 0x6A5AE0, dark: 0x7A5CE8),
                     saturation: 0.9, brightness: 0.55...0.9),
        LifinlyTheme(id: "soft", tr: "Yumuşak", en: "Soft", style: .tinted,
                     background: Pair(light: 0xFAFAFC, dark: 0x1C1C24),
                     surface: Pair(light: 0xFFFFFF, dark: 0x26262F),
                     accent: Pair(light: 0x6C63FF, dark: 0x8F88FF),
                     saturation: 0.9, brightness: 0.55...0.85),
        LifinlyTheme(id: "midnight", tr: "Gece Yarısı", en: "Midnight", style: .solid,
                     background: Pair(light: 0xEEF2FB, dark: 0x101A33),
                     gradientEnd: Pair(light: 0xE4E9F8, dark: 0x1D1236),
                     surface: Pair(light: 0xFFFFFF, dark: 0x1A2747),
                     accent: Pair(light: 0x3D63D9, dark: 0x7FA2FF),
                     saturation: 0.7, brightness: 0.55...0.75),
        // Deep blue fading to near black (Fan Control's first background)
        LifinlyTheme(id: "night", tr: "Gece", en: "Night", style: .glass,
                     background: Pair(light: 0xB5C1F1, dark: 0x293566),
                     gradientEnd: Pair(light: 0xA2A4AD, dark: 0x171921),
                     surface: Pair(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.08),
                     accent: Pair(light: 0x2F47B8, dark: 0x8EA5FF),
                     fill: Pair(light: 0x3B5BDB, dark: 0x4C6EF5),
                     saturation: 0.75, brightness: 0.55...0.8),
        LifinlyTheme(id: "glass", tr: "Cam", en: "Glass", style: .glass,
                     background: Pair(light: 0xDCEBFD, dark: 0x0D1F3D),
                     gradientEnd: Pair(light: 0xC6DFFB, dark: 0x14406B),
                     surface: Pair(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.12),
                     accent: Pair(light: 0x0A7AFF, dark: 0x5AA9FF),
                     saturation: 0.9, brightness: 0.55...0.85),
        LifinlyTheme(id: "sunset", tr: "Gün Batımı", en: "Sunset", style: .solid,
                     background: Pair(light: 0xFFF2E8, dark: 0x2A1631),
                     gradientEnd: Pair(light: 0xFFE4EC, dark: 0x3A1C1C),
                     surface: Pair(light: 0xFFFFFF, dark: 0x3A2038),
                     accent: Pair(light: 0xE8642C, dark: 0xFF9466),
                     saturation: 0.8, brightness: 0.6...0.8),
        LifinlyTheme(id: "ocean", tr: "Okyanus", en: "Ocean", style: .solid,
                     background: Pair(light: 0xEDF8FA, dark: 0x0C2229),
                     gradientEnd: Pair(light: 0xE2F0FB, dark: 0x0E1A33),
                     surface: Pair(light: 0xFFFFFF, dark: 0x143039),
                     accent: Pair(light: 0x138A9A, dark: 0x3CC9D9),
                     saturation: 0.7, brightness: 0.5...0.72),
        LifinlyTheme(id: "lavender", tr: "Lavanta", en: "Lavender", style: .tinted,
                     background: Pair(light: 0xF6F3FC, dark: 0x1E1932),
                     gradientEnd: Pair(light: 0xFBF0F7, dark: 0x2B1B36),
                     surface: Pair(light: 0xFFFFFF, dark: 0x2A2342),
                     accent: Pair(light: 0x7A5AE6, dark: 0xB39BFF),
                     saturation: 0.75, brightness: 0.65...0.9),
        LifinlyTheme(id: "graphite", tr: "Grafit", en: "Graphite", style: .outline,
                     background: Pair(light: 0xF2F2F4, dark: 0x1A1B1E),
                     surface: Pair(light: 0xFFFFFF, dark: 0x26272B),
                     accent: Pair(light: 0x3A3A3C, dark: 0xE5E5EA),
                     fill: Pair(light: 0x3A3A3C, dark: 0x636366),
                     saturation: 0.75, brightness: 0.55...0.8),
        LifinlyTheme(id: "oled", tr: "Gece (OLED)", en: "Night (OLED)", style: .neon,
                     background: Pair(light: 0xFFFFFF, dark: 0x000000),
                     surface: Pair(light: 0xF2F2F7, dark: 0x0E0E10),
                     accent: Pair(light: 0x0091C2, dark: 0x00E5FF),
                     fill: Pair(light: 0x0091C2, dark: 0x0091C2),
                     saturation: 1.05, brightness: 0.75...1.0),
    ]
}
