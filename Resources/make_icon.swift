import AppKit

// Draws the app icon: two speakers with a name tag on a blue gradient.
func draw(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let s = size / 1024
    let rect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bg = NSBezierPath(roundedRect: rect, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(calibratedRed: 0.20, green: 0.47, blue: 0.96, alpha: 1),
               ending: NSColor(calibratedRed: 0.42, green: 0.25, blue: 0.85, alpha: 1))!.draw(in: bg, angle: -60)

    func person(cx: CGFloat, cy: CGFloat, r: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy, width: 2 * r, height: 2 * r)).fill()
        let body = NSBezierPath(roundedRect: NSRect(x: cx - 1.8 * r, y: cy - 2.1 * r, width: 3.6 * r, height: 2.0 * r),
                                xRadius: 1.4 * r, yRadius: 1.4 * r)
        body.fill()
    }
    person(cx: 640 * s, cy: 560 * s, r: 80 * s, color: NSColor.white.withAlphaComponent(0.55))
    person(cx: 420 * s, cy: 520 * s, r: 100 * s, color: .white)

    // Sound wave
    NSColor.white.setStroke()
    for (i, rr) in [60.0, 110.0].enumerated() {
        let arc = NSBezierPath()
        arc.lineWidth = 26 * s
        arc.lineCapStyle = .round
        arc.appendArc(withCenter: NSPoint(x: 560 * s, y: 640 * s), radius: CGFloat(rr) * s * 1.6 + CGFloat(i) * 10 * s,
                      startAngle: 30, endAngle: 75)
        arc.stroke()
    }
    // Name tag
    let tag = NSBezierPath(roundedRect: NSRect(x: 230 * s, y: 190 * s, width: 564 * s, height: 130 * s),
                           xRadius: 65 * s, yRadius: 65 * s)
    NSColor.white.setFill(); tag.fill()
    NSColor(calibratedRed: 0.25, green: 0.38, blue: 0.92, alpha: 1).setFill()
    for (x, w) in [(300.0, 170.0), (490.0, 230.0)] {
        NSBezierPath(roundedRect: NSRect(x: CGFloat(x) * s, y: 235 * s, width: CGFloat(w) * s, height: 40 * s),
                     xRadius: 20 * s, yRadius: 20 * s).fill()
    }
    img.unlockFocus()
    return img
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(size: px).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
