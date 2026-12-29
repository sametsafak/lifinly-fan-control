// Draws the app icon: swift Tools/icon.swift <out.png> [round]
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let g = NSGraphicsContext.current!.cgContext

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 190, cornerHeight: 190, transform: nil)
g.saveGState()
g.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x000000, 0.35))
g.addPath(squircle); g.setFillColor(color(0x1B2A6B)); g.fillPath()
g.restoreGState()

g.saveGState()
g.addPath(squircle); g.clip()
g.drawLinearGradient(gradient([color(0x5EF0D0), color(0x2C8CF4), color(0x2A2C8F)]),
                     start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
// a warm glow at the bottom right
g.drawRadialGradient(gradient([color(0x22D3EE, 0.9), color(0x22D3EE, 0)]),
                     startCenter: CGPoint(x: 860, y: 150), startRadius: 0,
                     endCenter: CGPoint(x: 860, y: 150), endRadius: 500, options: [])
g.restoreGState()

let center = CGPoint(x: 512, y: 512)
func disc(_ r: CGFloat, _ al: CGFloat) { g.setFillColor(color(0xFFFFFF, al)); g.fillEllipse(in: CGRect(x: 512-r, y: 512-r, width: 2*r, height: 2*r)) }
let blade = CGMutablePath()
blade.move(to: CGPoint(x: -30, y: 60))
blade.addCurve(to: CGPoint(x: 40, y: 290), control1: CGPoint(x: -120, y: 150), control2: CGPoint(x: -90, y: 290))
blade.addCurve(to: CGPoint(x: 150, y: 215), control1: CGPoint(x: 110, y: 295), control2: CGPoint(x: 160, y: 265))
blade.addCurve(to: CGPoint(x: 55, y: 40), control1: CGPoint(x: 135, y: 150), control2: CGPoint(x: 55, y: 130))
blade.closeSubpath()

let petal = CGMutablePath()
petal.move(to: .zero)
petal.addCurve(to: CGPoint(x: 0, y: 320), control1: CGPoint(x: -150, y: 90), control2: CGPoint(x: -170, y: 320))
petal.addCurve(to: .zero, control1: CGPoint(x: 185, y: 320), control2: CGPoint(x: 150, y: 110))
let thin = CGMutablePath()
thin.move(to: CGPoint(x: -30, y: 60))
thin.addCurve(to: CGPoint(x: 80, y: 310), control1: CGPoint(x: -55, y: 180), control2: CGPoint(x: -5, y: 290))
thin.addCurve(to: CGPoint(x: 170, y: 240), control1: CGPoint(x: 130, y: 325), control2: CGPoint(x: 185, y: 290))
thin.addCurve(to: CGPoint(x: 45, y: 40), control1: CGPoint(x: 100, y: 200), control2: CGPoint(x: 55, y: 140))
thin.closeSubpath()
func fan(_ p: CGPath, _ n: Int, _ scale: CGFloat, _ top: CGColor, _ bot: CGColor, turn: CGFloat = 0) {
    for i in 0..<n {
        g.saveGState()
        g.translateBy(x: 512, y: 512); g.rotate(by: CGFloat(i) * 2 * .pi / CGFloat(n) + turn); g.scaleBy(x: scale, y: scale)
        g.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x10205A, 0.28))
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        g.addPath(p); g.clip()
        g.drawLinearGradient(gradient([top, bot]), start: CGPoint(x: 0, y: 300), end: CGPoint(x: 40, y: 30), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.endTransparencyLayer()
        g.restoreGState()
    }
}
func hub(_ r: CGFloat, dot: CGFloat) {
    g.setFillColor(color(0xFFFFFF)); g.fillEllipse(in: CGRect(x: 512-r, y: 512-r, width: 2*r, height: 2*r))
    if dot > 0 {
        g.saveGState(); g.addEllipse(in: CGRect(x: 512-dot, y: 512-dot, width: 2*dot, height: 2*dot)); g.clip()
        g.drawLinearGradient(gradient([color(0x67E8F9), color(0x0EA5E9)]), start: CGPoint(x: 512-dot, y: 512+dot), end: CGPoint(x: 512+dot, y: 512-dot), options: [])
        g.restoreGState()
    }
}
let w = color(0xFFFFFF), lw = color(0xD6ECFF)
disc(385, 0.16); fan(blade, 5, 1.12, w, lw); hub(92, dot: 55)
// "round": an exact enlargement of the panel's SpinningLogo (56 units → 824 px); used in the Dock and in the app.
if CommandLine.arguments.contains("round") {
    let k = body.width / 56
    g.clear(CGRect(x: 0, y: 0, width: size, height: size))
    func circle(_ d: CGFloat) -> CGRect { CGRect(x: 512 - d / 2, y: 512 - d / 2, width: d, height: d) }
    func fill(_ rect: CGRect, _ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
        g.saveGState(); g.addEllipse(in: rect); g.clip()
        g.drawLinearGradient(gradient(colors), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
    fill(body, [color(0x5EF0D1), color(0x2B8CF5), color(0x292B8F)], CGPoint(x: body.minX, y: body.maxY), CGPoint(x: body.maxX, y: body.minY))
    g.setFillColor(color(0xFFFFFF, 0.16)); g.fillEllipse(in: circle(52 * k))
    g.setFillColor(color(0xFFFFFF))
    for i in 0..<5 {
        g.saveGState()
        g.translateBy(x: 512, y: 512); g.scaleBy(x: body.width / 720 * 0.85, y: body.width / 720 * 0.85); g.rotate(by: CGFloat(i) * 2 * .pi / 5)
        g.addPath(blade); g.fillPath()
        g.restoreGState()
    }
    g.fillEllipse(in: circle(12 * k))
    let dot = circle(7 * k)
    fill(dot, [color(0x59C7F9), color(0x38BDF7)], CGPoint(x: 512, y: dot.maxY), CGPoint(x: 512, y: dot.minY))
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
