// Redraws scripts/AppIcon.icns: swift scripts/make-icon.swift
import AppKit

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceMuse.iconset")
try? FileManager.default.removeItem(at: folder)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int, _ name: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()
    NSColor.white.setFill()
    let width: CGFloat = 40, gap: CGFloat = 32, tallest: CGFloat = 340
    let heights: [CGFloat] = [41, 107, 168, 86, 133, 55]
    var x = 512 - (CGFloat(heights.count) * width + CGFloat(heights.count - 1) * gap) / 2
    for value in heights {
        let height = value / 168 * tallest
        let bar = NSRect(x: x, y: 512 - height / 2, width: width, height: height)
        NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
        x += width + gap
    }
    // Four selection corners around the waveform, kept at least 1.5 px wide.
    NSColor.white.setStroke()
    let half: CGFloat = 272, length: CGFloat = 132, radius: CGFloat = 112
    for (dx, dy) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
        let corner = NSPoint(x: 512 - dx * half, y: 512 - dy * half)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: corner.x, y: corner.y + dy * length))
        path.appendArc(from: corner, to: NSPoint(x: corner.x + dx * length, y: corner.y), radius: radius)
        path.line(to: NSPoint(x: corner.x + dx * length, y: corner.y))
        path.lineWidth = max(34, 1.5 / scale)
        path.lineCapStyle = .round
        path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
}

for size in [16, 32, 128, 256, 512] {
    try draw(size, "icon_\(size)x\(size).png")
    try draw(size * 2, "icon_\(size)x\(size)@2x.png")
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", folder.path, "-o", "scripts/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
