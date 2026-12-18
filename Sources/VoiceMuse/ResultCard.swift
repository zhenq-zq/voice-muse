import AppKit
import VoiceMuseCore

/// A small floating card holding the last result. It never takes focus, so
/// "paste" goes into whatever input box the user clicked last, and the picture
/// can be dragged anywhere.
enum ResultCard {
    private static var panel: NSPanel?

    static func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func show(_ output: Output, on screen: NSScreen? = NSScreen.main,
                     paste: @escaping () -> Void) {
        close()
        guard let screen, let image = NSImage(data: output.png), image.size.width > 0 else { return }
        let width: CGFloat = 256, inset: CGFloat = 10, buttonHeight: CGFloat = 32
        let thumbWidth = width - inset * 2
        let thumbHeight = min(180, (thumbWidth * image.size.height / image.size.width).rounded())
        let size = CGSize(width: width, height: thumbHeight + buttonHeight + inset * 3)
        let origin = CGPoint(x: screen.visibleFrame.maxX - size.width - 16,
                             y: screen.visibleFrame.minY + 16)
        let p = NSPanel(contentRect: CGRect(origin: origin, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true

        // Frosted glass, like a system notification.
        let glass = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        glass.material = .popover
        glass.state = .active
        glass.maskImage = roundedMask(radius: 18)

        let thumbnail = DragImageView(frame: CGRect(x: inset, y: buttonHeight + inset * 2,
                                                    width: thumbWidth, height: thumbHeight))
        thumbnail.image = image
        thumbnail.file = output.folder.appendingPathComponent("mark.png")
        thumbnail.text = output.text
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 10
        thumbnail.layer?.cornerCurve = .continuous
        thumbnail.layer?.masksToBounds = true
        thumbnail.layer?.borderWidth = 0.5
        thumbnail.layer?.borderColor = NSColor(white: 0, alpha: 0.12).cgColor
        glass.addSubview(thumbnail)

        let pasteButton = CardButton(title: "贴到当前框", fill: .controlAccentColor, ink: .white, action: paste)
        pasteButton.frame = CGRect(x: inset, y: inset, width: thumbWidth, height: buttonHeight)
        glass.addSubview(pasteButton)

        let closeButton = CardButton(title: "✕", fill: NSColor(white: 0, alpha: 0.5), ink: .white) { close() }
        closeButton.frame = CGRect(x: width - inset - 26, y: size.height - inset - 26, width: 20, height: 20)
        glass.addSubview(closeButton)

        p.contentView = glass
        // Slides in from the screen edge.
        p.alphaValue = 0
        p.setFrameOrigin(CGPoint(x: origin.x + 28, y: origin.y))
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
            p.animator().setFrame(CGRect(origin: origin, size: size), display: true)
        }
        panel = p
        if Settings.cardSeconds > 0 { expire(p, after: Double(Settings.cardSeconds)) }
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

/// A flat pill (or, when square, round) button.
private final class CardButton: NSButton {
    private var handler: () -> Void = {}
    private var fill = NSColor.clear

    convenience init(title: String, fill: NSColor, ink: NSColor, action: @escaping () -> Void) {
        self.init(frame: .zero)
        handler = action
        self.fill = fill
        isBordered = false
        wantsLayer = true
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: title.count > 1 ? 13 : 10, weight: .semibold),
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

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0 else { return }
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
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
        Toast.show("已拖入。若缺文字，按 ⌘V 补上", seconds: 3)
    }
}
