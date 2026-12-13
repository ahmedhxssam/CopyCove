// Build the Finder background at 1x and 2x. The icons and file labels belong
// to Finder. Only the separate layout preview draws them into the artwork.
import AppKit

let args = CommandLine.arguments
let preview = args[1] == "preview"
let input = URL(fileURLWithPath: args[2])
let output = URL(fileURLWithPath: args[3])
let dims = args.dropFirst(4).map { CGFloat(Int($0)!) }
let (width, height, left, right, row, side) = (dims[0], dims[1], dims[2], dims[3], dims[4], dims[5])
let canvas = NSRect(x: 0, y: 0, width: width, height: height)
let artwork = NSImage(contentsOf: input)!
let ink = NSColor(srgbRed: 0.025, green: 0.22, blue: 0.27, alpha: 1)
let teal = NSColor(srgbRed: 0.0, green: 0.49, blue: 0.48, alpha: 1)
_ = NSApplication.shared

func centered(_ text: String, x: CGFloat, top: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let bounds = (text as NSString).size(withAttributes: attributes)
    let origin = NSPoint(x: (x - bounds.width / 2).rounded(), y: height - top - bounds.height)
    (text as NSString).draw(at: origin, withAttributes: attributes)
}

func drawGuide() {
    centered("Install CopyCove", x: width / 2, top: 35, size: 31, weight: .bold, color: ink)
    centered("Drag CopyCove to the Applications folder.", x: width / 2, top: 81,
             size: 15, weight: .medium, color: ink.withAlphaComponent(0.83))

    // Match the wave in the app mark. Keep both ends clear of the hit targets.
    let mid = (right + left) / 2
    let y = height - row
    let path = NSBezierPath()
    path.move(to: NSPoint(x: mid - 56, y: y))
    path.curve(to: NSPoint(x: mid + 52, y: y),
               controlPoint1: NSPoint(x: mid - 14, y: y + 22),
               controlPoint2: NSPoint(x: mid + 15, y: y - 22))
    path.move(to: NSPoint(x: mid + 29, y: y + 9))
    path.line(to: NSPoint(x: mid + 53, y: y))
    path.line(to: NSPoint(x: mid + 42, y: y - 23))
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = 6
    teal.setStroke()
    path.stroke()
}

func drawPreview() {
    let volume = input.deletingLastPathComponent()
    let icon = volume.appendingPathComponent("CopyCove.app/Contents/Resources/CopyCove.icns")
    let folder = NSWorkspace.shared.icon(forFile: volume.appendingPathComponent("Applications").path)
    let entries = [(left, NSImage(contentsOf: icon)!, "CopyCove"), (right, folder, "Applications")]
    for (x, image, label) in entries {
        image.draw(in: NSRect(x: x - side / 2, y: height - row - side / 2, width: side, height: side))
        centered(label, x: x, top: row + side / 2 + 5, size: 13, weight: .medium, color: .black)
    }
}

func render(_ scale: Int) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width) * scale,
        pixelsHigh: Int(height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    context.imageInterpolation = .high
    artwork.draw(in: canvas)
    if preview { drawPreview() } else { drawGuide() }
    context.flushGraphics()
    let url = preview ? output : output.appendingPathComponent(scale == 1 ? "Cove.png" : "Cove@2x.png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

if preview {
    for scale in [1, 2] {
        guard artwork.representations.contains(where: {
            $0.pixelsWide == Int(width) * scale && $0.pixelsHigh == Int(height) * scale
        }) else { fatalError("Missing \(scale)x Finder background") }
    }
    try render(1)
} else {
    try render(1)
    try render(2)
}
