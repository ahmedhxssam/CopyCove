// Render the app mark directly at each icon size. No image tools or network required.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func render(_ side: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let scale = CGFloat(side) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    func paint(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    func tile(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: CGRect(x: x, y: y, width: size, height: size),
                     xRadius: radius, yRadius: radius)
    }
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    // NSShadow uses device units, independent of the scaled drawing context.
    shadow.shadowOffset = NSSize(width: 0, height: -14 * scale)
    shadow.shadowBlurRadius = 25 * scale
    shadow.shadowColor = paint(0x071c3a, 0.32)
    shadow.set()
    let base = tile(92, 92, 840, 197)
    paint(0x194567).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [paint(0x41e3c5), paint(0x0d9899), paint(0x093559)])!
        .draw(in: base, angle: -62)
    base.lineWidth = 4
    paint(0xffffff, 0.32).setStroke()
    base.stroke()

    let back = tile(272, 395, 368, 92)
    paint(0xafffee).setFill()
    back.fill()
    let front = tile(384, 263, 377, 94)
    front.lineWidth = 34
    paint(0x0c8089).setStroke()
    front.stroke()
    NSGradient(starting: .white, ending: paint(0xe1fff8))!.draw(in: front, angle: -90)
    let wave = NSBezierPath()
    wave.move(to: CGPoint(x: 461, y: 432))
    wave.curve(to: CGPoint(x: 685, y: 477),
               controlPoint1: CGPoint(x: 525, y: 544), controlPoint2: CGPoint(x: 618, y: 367))
    wave.lineWidth = 40
    wave.lineCapStyle = .round
    paint(0x09878a).setStroke()
    wave.stroke()
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 1 ? "" : "@2x"
        let name = "icon_\(size)x\(size)\(suffix).png"
        try render(size * factor).write(to: folder.appendingPathComponent(name))
    }
}
