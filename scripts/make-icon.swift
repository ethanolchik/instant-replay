// Draws the app icon. Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(red: 0.17, green: 0.19, blue: 0.24, alpha: 1),
               ending: NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))!.draw(in: tile, angle: -90)

    // An open ring with an arrowhead: rewind around a record dot.
    let center = NSPoint(x: 512 * s, y: 512 * s), radius = 235 * s
    let ring = NSBezierPath()
    ring.appendArc(withCenter: center, radius: radius, startAngle: 125, endAngle: 60, clockwise: false)
    ring.lineWidth = 62 * s
    ring.lineCapStyle = .round
    NSColor.white.setStroke()
    ring.stroke()
    let angle = 125 * CGFloat.pi / 180
    let tip = NSPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: tip.x + 125 * s, y: tip.y + 70 * s))
    arrow.line(to: NSPoint(x: tip.x - 45 * s, y: tip.y + 110 * s))
    arrow.line(to: NSPoint(x: tip.x + 5 * s, y: tip.y - 75 * s))
    arrow.close()
    arrow.lineWidth = 30 * s
    arrow.lineJoinStyle = .round
    NSColor.white.setFill()
    arrow.fill()
    arrow.stroke()
    NSColor(red: 1, green: 0.27, blue: 0.23, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 95 * s, y: center.y - 95 * s, width: 190 * s, height: 190 * s)).fill()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: output.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: output.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
