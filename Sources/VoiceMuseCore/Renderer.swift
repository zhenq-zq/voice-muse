import AppKit

/// One accent color, thin lines, small numbered dots.
public enum Renderer {
    public static let accent = NSColor(srgbRed: 0.84, green: 0.27, blue: 0.18, alpha: 1) // 朱
    private static let halo = NSColor(white: 1, alpha: 0.85)
    private static let badge: CGFloat = 24
    /// Longest side of the exported image, in pixels.
    public static let maxSide: CGFloat = 1600

    /// Draws into the current flipped (top-left origin) graphics context.
    /// `unit` enlarges the strokes and badges without moving the marks.
    public static func draw(_ marks: [Mark], in bounds: CGRect, unit u: CGFloat = 1) {
        for mark in marks {
            switch mark.kind {
            case .box:
                stroke(NSBezierPath(roundedRect: mark.rect, xRadius: 3 * u, yRadius: 3 * u), u)
                drawBadge(mark.number, at: mark.rect.origin, in: bounds, u)
            case .pen:
                let path = NSBezierPath()
                path.move(to: mark.from)
                for point in mark.points.dropFirst() { path.line(to: point) }
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                stroke(path, u)
                drawBadge(mark.number, at: mark.from, in: bounds, u)
            case .arrow:
                drawArrow(from: mark.from, to: mark.to, u)
                drawBadge(mark.number, at: mark.from, in: bounds, u)
            }
        }
    }

    private static func stroke(_ path: NSBezierPath, _ u: CGFloat) {
        halo.setStroke()
        path.lineWidth = 4.5 * u
        path.stroke()
        accent.setStroke()
        path.lineWidth = 2.5 * u
        path.stroke()
    }

    private static func drawArrow(from: CGPoint, to: CGPoint, _ u: CGFloat) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let length = 14 * u
        func wing(_ delta: CGFloat) -> CGPoint {
            CGPoint(x: to.x - length * cos(angle + delta), y: to.y - length * sin(angle + delta))
        }
        let shaft = NSBezierPath()
        shaft.move(to: from)
        shaft.line(to: CGPoint(x: to.x - 9 * u * cos(angle), y: to.y - 9 * u * sin(angle)))
        shaft.lineCapStyle = .round
        stroke(shaft, u)
        let head = NSBezierPath()
        head.move(to: to)
        head.line(to: wing(0.42))
        head.line(to: wing(-0.42))
        head.close()
        halo.setStroke()
        head.lineWidth = 2 * u
        head.stroke()
        accent.setFill()
        head.fill()
    }

    private static func drawBadge(_ number: Int, at center: CGPoint, in bounds: CGRect, _ u: CGFloat) {
        let diameter = badge * u
        let half = diameter / 2 + u
        let c = CGPoint(x: min(max(center.x, bounds.minX + half), bounds.maxX - half),
                        y: min(max(center.y, bounds.minY + half), bounds.maxY - half))
        let rect = CGRect(x: c.x - diameter / 2, y: c.y - diameter / 2, width: diameter, height: diameter)
        halo.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: -1.5 * u, dy: -1.5 * u)).fill()
        accent.setFill()
        NSBezierPath(ovalIn: rect).fill()
        let text = "\(number)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 14 * u, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2), withAttributes: attributes)
    }

    /// Composites the marks onto a screenshot and returns PNG data.
    /// `pointSize` is the screen size the mark coordinates refer to.
    public static func png(screenshot: CGImage, pointSize: CGSize, marks: [Mark]) -> Data? {
        let fit = min(1, maxSide / CGFloat(max(screenshot.width, screenshot.height)))
        let width = Int((CGFloat(screenshot.width) * fit).rounded())
        let height = Int((CGFloat(screenshot.height) * fit).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(screenshot, in: CGRect(x: 0, y: 0, width: width, height: height))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(width) / pointSize.width, y: -CGFloat(height) / pointSize.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        // Keep numbers legible when a large screen is scaled down.
        draw(marks, in: CGRect(origin: .zero, size: pointSize), unit: max(1, pointSize.width / CGFloat(width)))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
