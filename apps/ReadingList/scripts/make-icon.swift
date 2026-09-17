// Rebuild the geometric book icon with Apple's native drawing APIs.
import AppKit
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [16, 32, 64, 128, 256, 512, 1024]
for size in sizes {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(size) / 1024
    let transform = AffineTransform(scale: scale); (transform as NSAffineTransform).concat()
    NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.92, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024)).fill()
    NSColor(calibratedRed: 0.20, green: 0.39, blue: 0.29, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 235, y: 170, width: 565, height: 680), xRadius: 58, yRadius: 58).fill()
    NSColor(calibratedRed: 0.82, green: 0.88, blue: 0.79, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 277, y: 208, width: 477, height: 66), xRadius: 25, yRadius: 25).fill()
    NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.92, alpha: 1).setFill()
    let ribbon = NSBezierPath(); ribbon.move(to: NSPoint(x: 583, y: 850)); ribbon.line(to: NSPoint(x: 583, y: 603)); ribbon.line(to: NSPoint(x: 641, y: 649)); ribbon.line(to: NSPoint(x: 699, y: 603)); ribbon.line(to: NSPoint(x: 699, y: 850)); ribbon.close(); ribbon.fill()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent("icon-\(size).png"))
}
