import AppKit
import VoiceMuseCore

/// Takes the keyboard without activating Voice Muse, like a launcher: a dictation
/// input method can type into it, and the app you came from stays in front.
final class OverlayPanel: NSPanel {
    let canvas: OverlayView
    let dictation = DictationCard()
    let tools = ToolPicker()
    private var capsuleWatch: Timer?
    private var hovered: MarkKind?

    init(screen: NSScreen, screenshot: CGImage, destination: String?,
         now: @escaping (TimeInterval) -> Double) {
        canvas = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size),
                             screenshot: screenshot, now: now)
        dictation.now = now
        dictation.showHint(destination: destination)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isOpaque = false // lets the input method's capsule show through the holes
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        contentView = canvas
        // Mirrors the input method's capsule: centred on the visible area, just off its edge.
        let visible = screen.visibleFrame
        dictation.place(topCenter: CGPoint(x: visible.midX - screen.frame.minX,
                                           y: screen.frame.maxY - visible.maxY + 5))
        canvas.addSubview(dictation)
        // Just right of where the capsule grows to, level with it.
        let beside = visible.midX - screen.frame.minX + DictationCard.open.width / 2 + 28
        tools.setFrameOrigin(CGPoint(x: min(beside, visible.maxX - screen.frame.minX - tools.frame.width - 8),
                                     y: screen.frame.maxY - visible.maxY + 5))
        tools.onChange = { [weak canvas] in canvas?.tool = $0 }
        canvas.addSubview(tools)
        // Both can be dragged; where they are left is remembered, a double click puts them back.
        canvas.controls = [dictation, tools]
        let home = [ObjectIdentifier(dictation): dictation.frame.origin, ObjectIdentifier(tools): tools.frame.origin]
        let names = [ObjectIdentifier(dictation): "capsule", ObjectIdentifier(tools): "tools"]
        for control in canvas.controls {
            let offset = Settings.offset(of: names[ObjectIdentifier(control)]!)
            let origin = home[ObjectIdentifier(control)]!
            canvas.move(control, to: CGPoint(x: origin.x + offset.width, y: origin.y + offset.height))
        }
        // The capsule opens wide while you talk; the icons stay clear of it wherever either was left.
        let open = dictation.openFrame
        if tools.frame.intersects(open.insetBy(dx: -16, dy: 0)) {
            let right = open.maxX + 28
            let x = right + tools.frame.width <= canvas.bounds.width ? right : open.minX - 28 - tools.frame.width
            canvas.move(tools, to: CGPoint(x: x, y: tools.frame.minY))
        }
        canvas.onClick = { [weak tools] view, point in
            if view === tools { _ = tools?.pick(at: point) }
        }
        canvas.onMoved = { [unowned canvas] view in
            let origin = home[ObjectIdentifier(view)]!
            // The capsule may be open; its centre is what stays put.
            let dx = view === canvas.controls[0] ? (view.frame.midX - canvas.restingCentre) : view.frame.minX - origin.x
            Settings.setOffset(CGSize(width: dx, height: view.frame.minY - origin.y),
                               of: names[ObjectIdentifier(view)]!)
        }
        canvas.onReset = { [weak canvas] view in
            Settings.setOffset(nil, of: names[ObjectIdentifier(view)]!)
            canvas?.move(view, to: home[ObjectIdentifier(view)]!)
        }
        canvas.restingCentre = visible.midX - screen.frame.minX
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    /// Some voice software types by pasting, and an app without menus has no ⌘V of its own.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "v" {
            dictation.textView.pasteAsPlainText(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func present() {
        makeKeyAndOrderFront(nil)
        makeFirstResponder(dictation.textView)
        capsuleWatch = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.revealInputCapsule()
                let mouse = NSEvent.mouseLocation
                self.hover(at: CGPoint(x: mouse.x - self.frame.minX, y: self.frame.maxY - mouse.y))
            }
        }
    }

    /// Selects the icon the pointer has rested on for two looks in a row, never mid-stroke.
    /// `p` is in the canvas's coordinates.
    func hover(at p: CGPoint) {
        let kind = canvas.isBusy ? nil : tools.kind(at: p)
        if let kind, kind == hovered, kind != canvas.tool { tools.select(kind) }
        hovered = kind
    }

    override func orderOut(_ sender: Any?) {
        capsuleWatch?.invalidate()
        capsuleWatch = nil
        super.orderOut(sender)
    }

    /// The voice software's own capsule (e.g. 豆包's waveform) sits far below this window,
    /// and another app's window cannot be raised, so cut a hole where it is.
    private func revealInputCapsule() {
        let inputMethods = Set(NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier?.contains("inputmethod") == true }
            .map(\.processIdentifier))
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        // Window bounds start at the top left of the primary screen.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        let holes: [CGRect] = list.compactMap { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let layer = window[kCGWindowLayer as String] as? Int, layer >= 0, layer < level.rawValue,
                  // Other voice apps float above ordinary windows but below the Dock.
                  inputMethods.contains(pid) || (1..<20).contains(layer),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bounds),
                  (20...600).contains(r.width), (16...120).contains(r.height) else { return nil }
            return r.offsetBy(dx: -frame.minX, dy: -(primaryHeight - frame.maxY))
        }
        canvas.holes = holes
    }
}

/// Dictation streams its words as marked text, which `textDidChange` never reports.
final class LiveTextView: NSTextView {
    var onMarkedText: () -> Void = {}

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onMarkedText()
        scrollToEndOfDocument(nil)
    }
}

/// A capsule with the paste destination that grows to show the live dictation text.
/// Clicks pass through to the canvas.
final class DictationCard: NSView, NSTextViewDelegate {
    let textView = LiveTextView(frame: CGRect(x: 0, y: 0, width: 524, height: 52))
    private(set) var insertions: [Align.Insertion] = []
    private(set) var lastChange = Date.distantPast
    var now: (TimeInterval) -> Double = { _ in 0 }
    private let label = NSTextField(labelWithString: "")
    /// Same size as 豆包's capsule while there is no text.
    private static let idle = CGSize(width: 168, height: 32)
    static let open = CGSize(width: 560, height: 88)
    private var topCenter = CGPoint.zero
    private var expanded = false

    func showHint(destination: String?) {
        let hint = NSMutableAttributedString()
        func add(_ s: String, _ color: NSColor) {
            hint.append(NSAttributedString(string: s, attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: color, .kern: 0.4,
            ]))
        }
        add("●  ", Renderer.accent)
        add(destination.map { "贴到 \($0)" } ?? "完成后手动贴", .white)
        label.attributedStringValue = hint
    }

    func place(topCenter: CGPoint) {
        self.topCenter = topCenter
        frame = targetFrame
    }

    /// Where it will be once it has grown around the words.
    var openFrame: CGRect {
        CGRect(origin: CGPoint(x: topCenter.x - Self.open.width / 2, y: topCenter.y), size: Self.open)
    }

    /// Moved by hand: it keeps growing from wherever it was left.
    func moved() { topCenter = CGPoint(x: frame.midX, y: frame.minY) }

    /// The parent is flipped, so the top edge stays put and the capsule grows downward.
    private var targetFrame: CGRect {
        let size = expanded ? Self.open : Self.idle
        return CGRect(x: (topCenter.x - size.width / 2).rounded(), y: topCenter.y,
                      width: size.width, height: size.height)
    }

    private let scroll = NSScrollView(frame: CGRect(x: 18, y: 6, width: 524, height: 1))

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.idle))
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.84).cgColor
        layer?.cornerRadius = Self.idle.height / 2
        layer?.masksToBounds = true

        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.frame = CGRect(x: 0, y: 8, width: Self.idle.width, height: 16)
        label.autoresizingMask = [.width, .minYMargin]
        addSubview(label)

        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .white
        textView.insertionPointColor = Renderer.accent
        textView.drawsBackground = false
        textView.isRichText = false
        textView.delegate = self
        textView.onMarkedText = { [weak self] in self?.resize() }
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        // Never hidden: a hidden view cannot take the dictated text.
        scroll.drawsBackground = false
        scroll.documentView = textView
        addSubview(scroll)
    }

    private func resize() {
        guard expanded == textView.string.isEmpty else { return }
        expanded.toggle()
        scroll.frame.size.height = expanded ? Self.open.height - 36 : 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().frame = targetFrame
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func textDidChange(_ notification: Notification) {
        lastChange = Date()
        insertions.append(.init(length: textView.string.count, time: now(ProcessInfo.processInfo.systemUptime)))
        resize()
        textView.scrollToEndOfDocument(nil)
    }

    /// Dictation revises its last words shortly after you stop talking.
    var isSettled: Bool {
        !textView.hasMarkedText() && Date().timeIntervalSince(lastChange) > 0.7
    }
}

final class OverlayView: NSView {
    private(set) var marks: [Mark] = []
    private var draft: Mark?
    /// What a drag makes. Box mode keeps ⇧ for arrows; a click makes nothing.
    var tool = MarkKind.box
    /// See-through areas, so another app's floating control stays visible.
    var holes: [CGRect] = [] {
        didSet { if holes != oldValue { needsDisplay = true } }
    }
    private let screenshot: NSImage
    private let now: (TimeInterval) -> Double

    init(frame: CGRect, screenshot: CGImage, now: @escaping (TimeInterval) -> Double) {
        self.screenshot = NSImage(cgImage: screenshot, size: frame.size)
        self.now = now
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    /// The floating controls: pressing one drags it instead of drawing.
    var controls: [NSView] = []
    var onClick: (NSView, CGPoint) -> Void = { _, _ in }
    var onMoved: (NSView) -> Void = { _ in }
    var onReset: (NSView) -> Void = { _ in }
    /// Where the middle of the capsule is when nobody has moved it.
    var restingCentre: CGFloat = 0
    private var held: (view: NSView, grab: CGSize, start: CGPoint, moved: Bool)?
    private var lastClick: (view: NSView, time: TimeInterval)?

    /// Keeps the control on screen.
    func move(_ control: NSView, to origin: CGPoint) {
        control.setFrameOrigin(CGPoint(x: min(max(origin.x, 0), bounds.width - control.frame.width),
                                       y: min(max(origin.y, 0), bounds.height - control.frame.height)))
        (control as? DictationCard)?.moved()
    }

    override func mouseDown(with event: NSEvent) {
        press(at: convert(event.locationInWindow, from: nil), timestamp: event.timestamp)
    }

    override func mouseDragged(with event: NSEvent) {
        drag(to: convert(event.locationInWindow, from: nil),
             shift: event.modifierFlags.contains(.shift), timestamp: event.timestamp)
    }

    override func mouseUp(with event: NSEvent) {
        release(at: convert(event.locationInWindow, from: nil),
                shift: event.modifierFlags.contains(.shift), timestamp: event.timestamp)
    }

    func press(at p: CGPoint, timestamp: TimeInterval) {
        if let control = controls.first(where: { $0.frame.contains(p) }) {
            held = (control, CGSize(width: p.x - control.frame.minX, height: p.y - control.frame.minY), p, false)
            return
        }
        let t = now(timestamp)
        draft = Mark(number: marks.count + 1, kind: tool, from: p, to: p, start: t, end: t,
                     points: tool == .pen ? [p] : [])
        needsDisplay = true
    }

    func drag(to p: CGPoint, shift: Bool, timestamp: TimeInterval) {
        if var control = held {
            control.moved = control.moved || hypot(p.x - control.start.x, p.y - control.start.y) >= Mark.clickSlop
            held = control
            if control.moved {
                move(control.view, to: CGPoint(x: p.x - control.grab.width, y: p.y - control.grab.height))
            }
            return
        }
        guard var mark = draft else { return }
        mark.to = p
        if mark.kind == .pen {
            if let last = mark.points.last, hypot(p.x - last.x, p.y - last.y) >= 2 { mark.points.append(p) }
        } else {
            mark.kind = shift || tool == .arrow ? .arrow : .box
        }
        mark.end = now(timestamp)
        draft = mark
        needsDisplay = true
    }

    func release(at p: CGPoint, shift: Bool, timestamp: TimeInterval) {
        drag(to: p, shift: shift, timestamp: timestamp)
        if let control = held {
            held = nil
            if control.moved {
                lastClick = nil
                onMoved(control.view)
            } else if let last = lastClick, last.view === control.view,
                      timestamp - last.time < NSEvent.doubleClickInterval {
                lastClick = nil
                onReset(control.view)
            } else {
                lastClick = (control.view, timestamp)
                onClick(control.view, p)
            }
            return
        }
        if let draft, draft.isDeliberate { marks.append(draft) }
        draft = nil
        needsDisplay = true
    }

    /// A stroke or a drag of a control is under way.
    var isBusy: Bool { draft != nil || held != nil }

    /// A drag still in progress when the session ends counts too.
    var allMarks: [Mark] { marks + (draft.map { $0.isDeliberate ? [$0] : [] } ?? []) }

    override func draw(_ dirtyRect: NSRect) {
        screenshot.draw(in: bounds, from: .zero, operation: .copy, fraction: 1,
                        respectFlipped: true, hints: nil)
        NSColor.clear.set()
        for hole in holes { hole.fill(using: .copy) }
        Renderer.draw(allMarks, in: bounds)
    }
}

/// A short message that fades away on its own.
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String, on screen: NSScreen? = NSScreen.main, seconds: Double = 2.2) {
        panel?.orderOut(nil)
        guard let screen else { return }
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13)
        label.textColor = NSColor(white: 0.18, alpha: 1)
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 36, height: 34)
        let p = NSPanel(contentRect: CGRect(x: screen.frame.midX - size.width / 2,
                                            y: screen.visibleFrame.minY + 48,
                                            width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        let box = NSView(frame: CGRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(srgbRed: 0.98, green: 0.97, blue: 0.95, alpha: 0.97).cgColor
        box.layer?.cornerRadius = size.height / 2
        label.setFrameOrigin(CGPoint(x: 18, y: (size.height - label.frame.height) / 2))
        box.addSubview(label)
        p.contentView = box
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if panel === p { p.orderOut(nil) }
        }
    }
}
