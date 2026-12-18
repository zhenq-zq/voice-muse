import AppKit

/// Menu bar images: a capsule with four selection corners around the waveform.
/// The content turns red while marking and into three dots while processing.
enum MenuIcon {
    case idle, marking, processing

    /// Drawn on a 24 x 18 grid and shown 19 pt wide.
    private static let grid = NSSize(width: 24, height: 18)
    private static let scale: CGFloat = 19 / 24
    private static let heights: [CGFloat] = [41, 107, 168, 86, 133, 55]
    private static let red = NSColor(srgbRed: 0.84, green: 0.27, blue: 0.18, alpha: 1)

    var image: NSImage {
        let size = NSSize(width: Self.grid.width * Self.scale, height: Self.grid.height * Self.scale)
        let image = NSImage(size: size, flipped: false) { [self] _ in
            guard let context = NSGraphicsContext.current else { return false }
            context.cgContext.saveGState()
            context.cgContext.scaleBy(x: Self.scale, y: Self.scale)
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            // A template image is tinted by the menu bar; the red one has to follow it itself.
            (self == .marking ? NSColor.labelColor.withAlphaComponent(1) : .black).setFill()
            NSBezierPath(roundedRect: NSRect(origin: .zero, size: Self.grid), xRadius: 9, yRadius: 9).fill()
            if self == .marking {
                Self.red.set()
            } else {
                context.compositingOperation = .destinationOut
                NSColor.black.set()
            }
            Self.corners()
            if self == .processing { Self.dots() } else { Self.wave() }
            context.cgContext.endTransparencyLayer()
            context.cgContext.restoreGState()
            return true
        }
        image.isTemplate = self != .marking
        image.accessibilityDescription = "Voice Muse"
        return image
    }

    private static func corners() {
        let box = NSRect(x: 4.3, y: 2.8, width: 15.4, height: 12.4)
        let length: CGFloat = 3.4, radius: CGFloat = 2.8
        for (x, y, dx, dy) in [(box.minX, box.minY, 1.0, 1.0), (box.maxX, box.minY, -1.0, 1.0),
                               (box.minX, box.maxY, 1.0, -1.0), (box.maxX, box.maxY, -1.0, -1.0)] {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: y + dy * length))
            path.appendArc(from: NSPoint(x: x, y: y), to: NSPoint(x: x + dx * length, y: y), radius: radius)
            path.line(to: NSPoint(x: x + dx * length, y: y))
            path.lineWidth = 1.1
            path.lineCapStyle = .round
            path.stroke()
        }
    }

    private static func wave() {
        let width: CGFloat = 1, gap: CGFloat = 0.85
        var x = grid.width / 2 - (CGFloat(heights.count) * width + CGFloat(heights.count - 1) * gap) / 2
        for value in heights {
            let height = max(value / 168 * 8.4, width)
            let bar = NSRect(x: x, y: grid.height / 2 - height / 2, width: width, height: height)
            NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
            x += width + gap
        }
    }

    private static func dots() {
        for offset in [-3.4, 0, 3.4] {
            NSBezierPath(ovalIn: NSRect(x: grid.width / 2 + offset - 1.1, y: grid.height / 2 - 1.1,
                                        width: 2.2, height: 2.2)).fill()
        }
    }
}
