import AppKit
import CoreImage

/// The dark frosted pill that the capsule and the tool icons are made of. The screen under it
/// is frozen, so it is blurred once and each pill draws the piece it covers.
@MainActor
enum Glass {
    static let height: CGFloat = 44
    private(set) static var backdrop: NSImage?

    /// `size` is the screen's size in points.
    static func prepare(_ screenshot: CGImage, size: CGSize) {
        let shrink = 0.25
        let small = CIImage(cgImage: screenshot).transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
        let sigma = 10 * Double(screenshot.width) / size.width * shrink
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: small.extent)
        backdrop = CIContext().createCGImage(blurred, from: small.extent).map { NSImage(cgImage: $0, size: size) }
    }

    /// Lays the glass under everything else in `view`, which should be `height` tall.
    static func apply(to view: NSView) {
        view.wantsLayer = true
        view.layer?.shadowColor = NSColor(srgbRed: 0.08, green: 0.12, blue: 0.24, alpha: 1).cgColor
        view.layer?.shadowOpacity = 0.22
        view.layer?.shadowRadius = 12
        view.layer?.shadowOffset = CGSize(width: 0, height: -8)
        view.layer?.masksToBounds = false
        let pane = GlassPane(frame: view.bounds)
        pane.autoresizingMask = [.width, .height]
        view.addSubview(pane, positioned: .below, relativeTo: nil)
    }
}

final class GlassPane: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let radius = Glass.height / 2
        let pill = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        pill.addClip()
        if let backdrop = Glass.backdrop, let control = superview, let canvas = control.superview {
            let below = canvas.isFlipped ? canvas.bounds.height - control.frame.maxY : control.frame.minY
            backdrop.draw(in: CGRect(x: -control.frame.minX, y: -below,
                                     width: canvas.bounds.width, height: canvas.bounds.height))
        }
        NSColor(srgbRed: 24 / 255, green: 24 / 255, blue: 28 / 255, alpha: 0.68).setFill()
        pill.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.16).setStroke()
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
        edge.lineWidth = 0.5
        edge.stroke()
    }
}
