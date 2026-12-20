// Run `swift Scripts/MakeIcon.swift` from the project root to regenerate both icons.
import AppKit

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

// Each quarter begins and ends on a straight edge, with a soft shoulder into the curve.
func tile(inset: CGFloat = 0) -> NSBezierPath {
    let path = NSBezierPath()
    let radius = 412 - inset
    path.move(to: NSPoint(x: 512, y: 512 + radius))
    for turn in 0..<4 {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            var dx = x * radius, dy = y * radius
            for _ in 0..<turn { (dx, dy) = (dy, -dx) }
            return NSPoint(x: 512 + dx, y: 512 + dy)
        }
        path.line(to: point(0.32, 1))
        path.curve(to: point(0.88, 0.88), controlPoint1: point(0.66, 1), controlPoint2: point(0.77, 0.99))
        path.curve(to: point(1, 0.32), controlPoint1: point(0.99, 0.77), controlPoint2: point(1, 0.66))
        path.line(to: point(1, 0))
    }
    path.close()
    return path
}

func render(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    func shadowed(_ offset: CGFloat, blur: CGFloat, tint: NSColor, draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = tint
        shadow.shadowOffset = NSSize(width: 0, height: offset * scale)
        shadow.shadowBlurRadius = blur * scale
        shadow.set()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    let shape = tile()
    shadowed(-14, blur: 26, tint: color(0x001030, 0.28)) {
        color(0x1033af).setFill()
        shape.fill()
    }
    NSGradient(colors: [color(0x2456fd), color(0x087aff), color(0x2acbff)])!
        .draw(in: shape, angle: 115)
    NSGradient(starting: color(0x1422bd, 0.65), ending: color(0x1725df, 0))!
        .draw(in: shape, relativeCenterPosition: NSPoint(x: 0.68, y: -1.2))
    NSGradient(starting: color(0x4cf5ff, 0.42), ending: color(0x6aefff, 0))!
        .draw(in: shape, relativeCenterPosition: NSPoint(x: -0.74, y: 1.1))

    // A light-catching lip around the top and a darker contact edge below.
    let rim = tile()
    rim.append(tile(inset: 10))
    rim.windingRule = .evenOdd
    NSGradient(colors: [color(0x03177d, 0.38), color(0xb9f5ff, 0.16), color(0xffffff, 0.62)])!
        .draw(in: rim, angle: 90)

    let signal = NSBezierPath()
    signal.move(to: NSPoint(x: 233, y: 494))
    for (x, y) in [(351, 494), (438, 722), (552, 302), (633, 520), (774, 520)] {
        signal.line(to: NSPoint(x: x, y: y))
    }
    signal.lineCapStyle = .round
    signal.lineJoinStyle = .round
    signal.lineWidth = pixels <= 32 ? 78 : 68
    let dot = NSBezierPath(ovalIn: NSRect(x: 717, y: 463, width: 114, height: 114))
    shadowed(-10, blur: 14, tint: color(0x001893, 0.32)) {
        NSColor.white.set()
        context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        signal.stroke()
        dot.fill()
        context.cgContext.endTransparencyLayer()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent(".build/icon/Pulse.iconset")
let resources = root.appendingPathComponent("Resources")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let data = render(pixels: size * scale)
        try data.write(to: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
        if size * scale == 128 { try data.write(to: resources.appendingPathComponent("Pulse.png")) }
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", resources.appendingPathComponent("Pulse.icns").path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
