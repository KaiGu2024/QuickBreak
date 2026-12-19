// Draws the app icon: a person stretching. Usage: icon <output.iconset>
import AppKit

let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(red: 0.10, green: 0.45, blue: 0.33, alpha: 1),
               ending: NSColor(red: 0.24, green: 0.70, blue: 0.50, alpha: 1))!.draw(in: tile, angle: 90)
    NSColor.white.set()
    NSBezierPath(ovalIn: NSRect(x: 447, y: 575, width: 130, height: 130)).fill()
    let body = NSBezierPath()
    body.lineWidth = 56
    body.lineCapStyle = .round
    body.lineJoinStyle = .round
    func line(_ pts: [(CGFloat, CGFloat)]) {
        body.move(to: NSPoint(x: pts[0].0, y: pts[0].1))
        for p in pts.dropFirst() { body.line(to: NSPoint(x: p.0, y: p.1)) }
    }
    line([(400, 790), (345, 640), (512, 515), (679, 640), (624, 790)])   // arms overhead
    line([(512, 515), (512, 385)])
    line([(400, 225), (512, 385), (624, 225)])
    body.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png"))
}
