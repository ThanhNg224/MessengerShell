// Generates Resources/AppIcon.icns. Usage: swift tools/make-icon.swift [output.icns] [preview-dir]
// Every size is drawn natively from vector code (1024-unit design space), then packed with iconutil.
import AppKit

func squircle(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    let steps = 360
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func render(px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let g = ctx.cgContext
    g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let cs = CGColorSpaceCreateDeviceRGB()
    func col(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: cs, components: [CGFloat((h >> 16) & 255) / 255, CGFloat((h >> 8) & 255) / 255, CGFloat(h & 255) / 255, a])!
    }
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(body)

    // Drop shadow
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: col(0x000000, 0.32))
    g.addPath(shape); g.setFillColor(col(0x0A84FF)); g.fillPath()
    g.restoreGState()

    // Background gradient (diagonal blue -> violet)
    let bg = CGGradient(colorsSpace: cs, colors: [col(0x0A84FF), col(0x7B3FF2)] as CFArray, locations: [0, 1])!
    g.saveGState()
    g.addPath(shape); g.clip()
    g.drawLinearGradient(bg, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [])
    // Soft top-down light overlay
    let sheen = CGGradient(colorsSpace: cs, colors: [col(0xFFFFFF, 0.20), col(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    g.drawLinearGradient(sheen, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 520), options: [])
    g.restoreGState()

    // Inner highlight rim
    g.saveGState()
    g.addPath(shape); g.clip()
    g.addPath(shape); g.setStrokeColor(col(0xFFFFFF, 0.35)); g.setLineWidth(4)
    g.translateBy(x: 0, y: -1.5)
    g.strokePath()
    g.restoreGState()

    // Chat bubble with tail at bottom-left
    let bub = CGRect(x: 232, y: 346, width: 560, height: 400)
    let bubble = CGMutablePath()
    bubble.addRoundedRect(in: bub, cornerWidth: 150, cornerHeight: 150)
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: 282, y: 440))
    tail.addLine(to: CGPoint(x: 282, y: 262))
    tail.addCurve(to: CGPoint(x: 300, y: 250), control1: CGPoint(x: 282, y: 256), control2: CGPoint(x: 292, y: 246))
    tail.addLine(to: CGPoint(x: 470, y: 372))
    tail.closeSubpath()
    bubble.addPath(tail)

    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: col(0x1B0A5C, 0.30))
    g.addPath(bubble); g.setFillColor(col(0xFFFFFF)); g.fillPath()
    g.restoreGState()

    // Three-dot cut-outs showing the background gradient
    g.saveGState()
    let dots = CGMutablePath()
    for i in 0..<3 {
        let cx = 512 + CGFloat(i - 1) * 134, cy: CGFloat = 546
        dots.addEllipse(in: CGRect(x: cx - 42, y: cy - 42, width: 84, height: 84))
    }
    g.addPath(dots); g.clip()
    g.drawLinearGradient(bg, start: CGPoint(x: 100, y: 924), end: CGPoint(x: 924, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    g.restoreGState()

    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "Resources/AppIcon.icns"
let fm = FileManager.default
let tmp = fm.temporaryDirectory.appendingPathComponent("AppIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: tmp)
try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmp) }

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try render(px: base * scale).write(to: tmp.appendingPathComponent(name))
    }
}
if args.count > 2 {
    try fm.createDirectory(atPath: args[2], withIntermediateDirectories: true)
    for px in [32, 128, 1024] { try render(px: px).write(to: URL(fileURLWithPath: args[2]).appendingPathComponent("p\(px).png")) }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", tmp.path, "-o", out]
try p.run(); p.waitUntilExit()
exit(p.terminationStatus)
