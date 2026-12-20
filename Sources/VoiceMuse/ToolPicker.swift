import AppKit
import VoiceMuseCore

/// Three icons for the mark kinds: box, arrow, pen (F1, F2, F3).
/// Resting the pointer on one selects it: some voice software stops listening on a click or a key.
/// Like the capsule it takes no clicks itself; the canvas handles them.
final class ToolPicker: NSView {
    static let kinds: [(kind: MarkKind, symbol: String)] = [
        (.box, "rectangle"), (.arrow, "arrow.up.right"), (.pen, ""),
    ]
    private static let cell: CGFloat = 40
    private static let gap: CGFloat = 2
    private static let inset: CGFloat = 6
    var onChange: (MarkKind) -> Void = { _ in }
    private var dots: [NSView] = []
    private var icons: [NSImageView] = []

    init() {
        let count = CGFloat(Self.kinds.count)
        super.init(frame: CGRect(x: 0, y: 0, width: 2 * Self.inset + count * Self.cell + (count - 1) * Self.gap,
                                 height: Glass.height))
        Glass.apply(to: self)

        for (i, item) in Self.kinds.enumerated() {
            let x = Self.inset + (Self.cell + Self.gap) * CGFloat(i)
            // A view rather than a bare layer, so that it stays above the glass.
            let dot = NSView(frame: CGRect(x: x, y: 6, width: Self.cell, height: 32))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = 16
            addSubview(dot)
            dots.append(dot)

            let image = item.kind == .pen ? Self.pencil()
                : NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
            let icon = NSImageView(frame: CGRect(x: x + 9, y: 11, width: 22, height: 22))
            icon.image = image
            icon.imageScaling = .scaleProportionallyDown
            addSubview(icon)
            icons.append(icon)
        }
        highlight(.box)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// A pencil finishing a wavy line.
    private static func pencil() -> NSImage {
        let image = NSImage(size: NSSize(width: 44, height: 44), flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 3, y: 30))
            line.curve(to: NSPoint(x: 13, y: 28), controlPoint1: NSPoint(x: 6, y: 20), controlPoint2: NSPoint(x: 13, y: 21))
            line.curve(to: NSPoint(x: 23, y: 32), controlPoint1: NSPoint(x: 13, y: 37), controlPoint2: NSPoint(x: 19, y: 39))
            line.lineWidth = 2.2
            line.lineCapStyle = .round
            line.stroke()
            let lean = NSAffineTransform()
            lean.translateX(by: 23, yBy: 32)
            lean.rotate(byDegrees: -45)
            lean.concat()
            let tip = NSBezierPath()
            tip.move(to: .zero)
            tip.line(to: NSPoint(x: 6, y: -3.5))
            tip.line(to: NSPoint(x: 6, y: 3.5))
            tip.close()
            tip.fill()
            NSBezierPath(rect: NSRect(x: 7, y: -3.5, width: 12, height: 7)).fill()
            NSBezierPath(roundedRect: NSRect(x: 20, y: -3.5, width: 4, height: 7), xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func select(_ kind: MarkKind) {
        highlight(kind)
        onChange(kind)
    }

    /// The icon under `p`, in the parent's coordinates.
    func kind(at p: CGPoint) -> MarkKind? {
        guard frame.contains(p) else { return nil }
        let i = Int((p.x - frame.minX - Self.inset) / (Self.cell + Self.gap))
        return Self.kinds[min(max(i, 0), Self.kinds.count - 1)].kind
    }

    /// True when the click landed on the picker.
    func pick(at p: CGPoint) -> Bool {
        guard let kind = kind(at: p) else { return false }
        select(kind)
        return true
    }

    private func highlight(_ kind: MarkKind) {
        for (i, item) in Self.kinds.enumerated() {
            let on = item.kind == kind
            dots[i].layer?.backgroundColor = on ? NSColor(white: 1, alpha: 0.16).cgColor : NSColor.clear.cgColor
            icons[i].contentTintColor = NSColor(white: 0.96, alpha: on ? 1 : 0.7)
        }
    }
}
