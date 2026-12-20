import AppKit
import VoiceMuseCore

/// A small floating card holding the last result. It never takes focus, so
/// "paste" goes into whatever input box the user clicked last, and the picture
/// can be dragged anywhere.
enum ResultCard {
    private static var panel: NSPanel?

    private static var mascot: Mascot?
    /// The part of the window that looks like a card, and what it was built from.
    private static var face = CGRect.zero
    private static var shown: (output: Output, screen: NSScreen, stage: Stage?, pasted: Bool, paste: () -> Void)?

    /// Swaps the look where the card stands, when the app in front calls for another.
    static func wear(_ stage: Stage?) {
        guard let shown, let panel, panel.isVisible, shown.stage != stage else { return }
        let corner = CGPoint(x: panel.frame.minX + face.maxX, y: panel.frame.minY + face.minY)
        show(shown.output, on: shown.screen, stage: stage, pasted: shown.pasted, at: corner, paste: shown.paste)
    }

    static func close() {
        shown = nil
        mascot = nil
        panel?.orderOut(nil)
        panel = nil
    }

    static func show(_ output: Output, on screen: NSScreen? = NSScreen.main, stage: Stage? = nil,
                     pasted: Bool = false, at corner: CGPoint? = nil, paste: @escaping () -> Void) {
        close()
        guard let screen, let image = NSImage(data: output.png), image.size.width > 0 else { return }
        let thumbnail = DragImageView()
        thumbnail.image = image
        thumbnail.file = output.folder.appendingPathComponent("mark.png")
        thumbnail.text = output.text

        // With character art the card is hers; without it, the screenshot is the card.
        let poses = Mascot.poses(for: stage)
        let (content, card) = poses.isEmpty
            ? plain(thumbnail, image: image.size, paste: paste)
            : portrait(thumbnail, poses: poses, stage: stage!, pasted: pasted, paste: paste)

        let size = content.frame.size
        // The card's bottom right: where it was, else just inside the screen.
        let spot = corner ?? CGPoint(x: screen.visibleFrame.maxX - 16, y: screen.visibleFrame.minY + 16)
        let origin = CGPoint(x: spot.x - card.maxX, y: spot.y - card.minY)
        let p = NSPanel(contentRect: CGRect(origin: origin, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        // The portrait card draws its own shadow, which the moving figure cannot leave behind.
        p.hasShadow = poses.isEmpty
        p.contentView = content
        // Slides in from the screen edge.
        p.alphaValue = 0
        p.setFrameOrigin(CGPoint(x: origin.x + (corner == nil ? 28 : 0), y: origin.y))
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
            p.animator().setFrame(CGRect(origin: origin, size: size), display: true)
        }
        panel = p
        face = card
        shown = (output, screen, stage, pasted, paste)
        mascot?.appear()
        if Settings.cardSeconds > 0 { expire(p, after: Double(Settings.cardSeconds)) }
    }

    /// The content view and the part of it that looks like a card.
    private static func plain(_ thumbnail: DragImageView, image: CGSize,
                              paste: @escaping () -> Void) -> (NSView, CGRect) {
        let width: CGFloat = 256, inset: CGFloat = 10, buttonHeight: CGFloat = 32
        let thumbWidth = width - inset * 2
        let thumbHeight = min(180, (thumbWidth * image.height / image.width).rounded())
        let size = CGSize(width: width, height: thumbHeight + buttonHeight + inset * 3)

        // Frosted glass, like a system notification.
        let glass = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        glass.material = .popover
        glass.state = .active
        glass.maskImage = roundedMask(radius: 18)

        thumbnail.frame = CGRect(x: inset, y: buttonHeight + inset * 2, width: thumbWidth, height: thumbHeight)
        thumbnail.round(10, border: 0.5, color: NSColor(white: 0, alpha: 0.12))
        glass.addSubview(thumbnail)

        let pasteButton = CardButton(title: "粘贴到当前输入框", fill: .controlAccentColor, ink: .white, action: paste)
        pasteButton.frame = CGRect(x: inset, y: inset, width: thumbWidth, height: buttonHeight)
        glass.addSubview(pasteButton)

        let closeButton = CardButton(title: "✕", fill: NSColor(white: 0, alpha: 0.5), ink: .white) { close() }
        closeButton.frame = CGRect(x: width - inset - 26, y: size.height - inset - 26, width: 20, height: 20)
        glass.addSubview(closeButton)
        return (glass, glass.bounds)
    }

    /// A character card in the scene's colours: she peeks out of its top, the screenshot sits in front of her.
    private static func portrait(_ thumbnail: DragImageView, poses: [NSImage], stage: Stage, pasted: Bool,
                                 paste: @escaping () -> Void) -> (NSView, CGRect) {
        let colors = stage.colors
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
        let pad: CGFloat = 24, above: CGFloat = 58
        let card = CGRect(x: pad, y: pad, width: 216, height: 222)
        let content = NSView(frame: CGRect(x: 0, y: 0, width: card.width + pad * 2,
                                           height: pad + card.height + above))
        content.wantsLayer = true
        content.addSubview(Backdrop(frame: content.bounds, card: card,
                                    top: color(colors.glass).blended(withFraction: 0.34, of: color(colors.rim))!,
                                    bottom: color(colors.base), glow: color(colors.accent),
                                    rim: color(colors.rim, 0.5), charm: Charm.of(stage)))

        let figure = Mascot(poses: poses, charm: Charm.of(stage), width: 170, headroom: 42)
        figure.setFrameOrigin(CGPoint(x: card.midX - figure.frame.width / 2 + 8, y: card.minY + 118))
        content.addSubview(figure)
        mascot = figure

        thumbnail.fills = true
        thumbnail.frame = CGRect(x: card.midX - 64, y: card.minY + 46, width: 128, height: 76)
        thumbnail.round(8, border: 2.5, color: .white)
        thumbnail.frameCenterRotation = 3
        content.addSubview(thumbnail)

        let pasteButton = CardButton(title: "粘贴到当前输入框", fill: color(colors.accent), ink: color(colors.ink)) {
            mascot?.cheer()
            paste()
        }
        pasteButton.frame = CGRect(x: card.minX + 14, y: card.minY + 10, width: card.width - 28, height: 28)
        content.addSubview(pasteButton)

        let bubble = CardButton(title: pasted ? "已粘贴" : "待粘贴", fill: NSColor(white: 1, alpha: 0.94),
                                ink: color(colors.ink), size: 11) { mascot?.cheer() }
        bubble.frame = CGRect(x: card.minX + 8, y: card.maxY - 30, width: 66, height: 21)
        content.addSubview(bubble)

        let closeButton = CardButton(title: "✕", fill: NSColor(white: 0, alpha: 0.35), ink: .white) { close() }
        closeButton.frame = CGRect(x: card.maxX - 26, y: card.maxY - 26, width: 18, height: 18)
        content.addSubview(closeButton)
        return (content, card)
    }

    /// Waits while the pointer is on the card.
    private static func expire(_ card: NSPanel, after seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            guard panel === card else { return }
            if card.frame.contains(NSEvent.mouseLocation) { expire(card, after: 3) } else { close() }
        }
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: CGSize(width: edge, height: edge), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// The card behind the character: the scene's night sky, a lamp glow and her own drifting charms.
private final class Backdrop: NSView {
    init(frame: CGRect, card: CGRect, top: NSColor, bottom: NSColor, glow: NSColor, rim: NSColor, charm: Charm) {
        super.init(frame: frame)
        wantsLayer = true
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let shadow = CALayer()
        shadow.frame = card
        shadow.shadowPath = CGPath(roundedRect: shadow.bounds, cornerWidth: 24, cornerHeight: 24, transform: nil)
        shadow.shadowOpacity = 0.4
        shadow.shadowRadius = 12
        shadow.shadowOffset = CGSize(width: 0, height: -5)
        layer?.addSublayer(shadow)

        let body = CAGradientLayer()
        body.frame = card
        body.colors = [bottom.cgColor, top.cgColor]
        body.startPoint = CGPoint(x: 0.5, y: 0)
        body.endPoint = CGPoint(x: 0.5, y: 1)
        body.cornerRadius = 24
        body.cornerCurve = .continuous
        body.borderWidth = 1
        body.borderColor = rim.cgColor
        body.masksToBounds = true
        layer?.addSublayer(body)

        let lamp = CAGradientLayer()
        lamp.type = .radial
        lamp.frame = CGRect(x: card.width / 2 - 105, y: 62, width: 210, height: 210)
        lamp.colors = [glow.withAlphaComponent(0.62).cgColor, glow.withAlphaComponent(0).cgColor]
        lamp.startPoint = CGPoint(x: 0.5, y: 0.5)
        lamp.endPoint = CGPoint(x: 1, y: 1)
        body.addSublayer(lamp)
        if !still { pulse(lamp, from: 1, to: 0.55, over: 2.2) }

        charm.drift(into: body, area: CGRect(x: 16, y: 112, width: card.width - 32, height: card.height - 140), still: still)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func pulse(_ layer: CALayer, from: Float, to: Float, over duration: Double) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.autoreverses = true
        animation.repeatCount = .infinity
        layer.add(animation, forKey: "pulse")
    }
}

/// A flat pill (or, when square, round) button.
private final class CardButton: NSButton {
    private var handler: () -> Void = {}
    private var fill = NSColor.clear

    convenience init(title: String, fill: NSColor, ink: NSColor, size: CGFloat = 13,
                     action: @escaping () -> Void) {
        self.init(frame: .zero)
        handler = action
        self.fill = fill
        isBordered = false
        wantsLayer = true
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: title.count == 1 ? 10 : size, weight: .semibold),
            .foregroundColor: ink, .paragraphStyle: style,
        ])
        target = self
        self.action = #selector(fire)
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = fill.withAlphaComponent(isHighlighted ? 0.7 : fill.alphaComponent).cgColor
        layer?.cornerRadius = bounds.height / 2
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func fire() { handler() }
}

private final class DragImageView: NSView, NSDraggingSource {
    var image: NSImage?
    var file: URL?
    var text = ""
    /// Crops to fill the frame instead of showing the whole picture.
    var fills = false

    func round(_ radius: CGFloat, border: CGFloat, color: NSColor) {
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = border
        layer?.borderColor = color.cgColor
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0 else { return }
        let ratios = (bounds.width / image.size.width, bounds.height / image.size.height)
        let scale = fills ? max(ratios.0, ratios.1) : min(ratios.0, ratios.1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                              width: size.width, height: size.height))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let file, let image else { return }
        let picture = NSDraggingItem(pasteboardWriter: file as NSURL)
        picture.setDraggingFrame(bounds, contents: image)
        let words = NSDraggingItem(pasteboardWriter: text as NSString)
        words.setDraggingFrame(bounds, contents: nil)
        beginDraggingSession(with: [picture, words], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        guard operation != [] else { return }
        // Many chat boxes take only the file from a drop; keep the words ready.
        Clipboard.write(png: nil, text: text)
        Toast.show("已拖入 · 文本缺失时按 ⌘V 粘贴", seconds: 3)
    }
}
