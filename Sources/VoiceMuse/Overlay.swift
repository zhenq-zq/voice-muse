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

    init(screen: NSScreen, screenshot: CGImage,
         recorder: Recorder, canMark: @escaping () -> Bool,
         now: @escaping (TimeInterval) -> Double) {
        canvas = OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size),
                             screenshot: screenshot, now: now)
        dictation.now = now
        Glass.prepare(screenshot, size: screen.frame.size)
        dictation.timeline.level = { recorder.level(from: $0, to: $1) }
        dictation.recorder = recorder
        dictation.timeline.now = { now(ProcessInfo.processInfo.systemUptime) }
        dictation.timeline.marks = { [weak canvas] in canvas?.allMarks ?? [] }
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
        // The capsule at the top middle of the screen, the icons just right of it, level.
        let top = screen.frame.maxY - screen.visibleFrame.maxY + 5
        dictation.place(topCenter: CGPoint(x: screen.frame.width / 2, y: top))
        canvas.addSubview(dictation)
        tools.setFrameOrigin(CGPoint(x: dictation.frame.maxX + 16, y: top))
        tools.onChange = { [weak canvas] in canvas?.tool = $0 }
        canvas.addSubview(tools)
        // They drag as one, so they stay level; where they are left is remembered, and a
        // double click puts them back.
        canvas.controls = [dictation, tools]
        let home = dictation.frame.origin
        let offset = Settings.offset(of: "controls")
        canvas.shiftControls(by: offset)
        canvas.canMark = canMark
        canvas.onRefused = { [weak dictation] in dictation?.refuse() }
        canvas.onClick = { [weak tools] view, point in
            if view === tools { _ = tools?.pick(at: point) }
        }
        canvas.onMoved = { [unowned dictation] _ in
            Settings.setOffset(CGSize(width: dictation.frame.minX - home.x, height: dictation.frame.minY - home.y),
                               of: "controls")
        }
        canvas.onReset = { [weak canvas, unowned dictation] _ in
            Settings.setOffset(nil, of: "controls")
            canvas?.shiftControls(by: CGSize(width: home.x - dictation.frame.minX,
                                             height: home.y - dictation.frame.minY))
        }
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
        dictation.start()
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
        dictation.stop()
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

/// A capsule with a status dot and the voice timeline: green while waiting, red once the voice
/// software is recording. The words a dictation input method types land in a text view too
/// small to see. Clicks pass through to the canvas.
final class DictationCard: NSView, NSTextViewDelegate {
    let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 524, height: 52))
    let timeline = TimelineView(frame: CGRect(x: 41, y: (Glass.height - 28) / 2, width: 200, height: 28))
    weak var recorder: Recorder?
    /// Text length when the voice software last began to record.
    private(set) var baseline = 0
    private var wasListening = false
    private var stoppedAt = Date.distantPast
    private var listeningSince = Date.distantPast
    private var seen = ""
    private var refusedUntil = Date.distantPast
    /// Set once marking is over and only the words are awaited.
    var collecting = false
    private let status = NSTextField(labelWithString: "")
    private(set) var insertions: [Align.Insertion] = []
    private(set) var lastChange = Date.distantPast
    var now: (TimeInterval) -> Double = { _ in 0 }
    private let dot = NSView(frame: CGRect(x: 20, y: (Glass.height - 7) / 2, width: 7, height: 7))
    private let scroll = NSScrollView(frame: CGRect(x: 41, y: 6, width: 524, height: 1))
    private var redraw: Timer?
    private static let ready = NSColor(srgbRed: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 1)
    private static let listening = NSColor(srgbRed: 1, green: 69 / 255, blue: 58 / 255, alpha: 1)

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 261, height: Glass.height))
        Glass.apply(to: self)

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.layer?.backgroundColor = Self.ready.cgColor
        addSubview(dot)
        addSubview(timeline)
        status.font = .systemFont(ofSize: 12.5, weight: .medium)
        status.alignment = .center
        status.frame = CGRect(x: 36, y: (Glass.height - 17) / 2, width: 213, height: 17)
        addSubview(status)

        textView.font = .systemFont(ofSize: 14)
        textView.textColor = .clear
        textView.insertionPointColor = .clear
        textView.markedTextAttributes = [.foregroundColor: NSColor.clear]
        textView.drawsBackground = false
        textView.isRichText = false
        textView.delegate = self
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        // Never hidden: a hidden view cannot take the dictated text.
        scroll.drawsBackground = false
        scroll.documentView = textView
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The parent is flipped, so the top edge stays put.
    func place(topCenter: CGPoint) {
        setFrameOrigin(CGPoint(x: (topCenter.x - frame.width / 2).rounded(), y: topCenter.y))
    }

    func start() {
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        redraw = timer
    }

    func refresh() {
        observe()
        let listening = recorder?.isListening == true
        if listening && !wasListening {
            baseline = textView.string.count
            listeningSince = Date()
        }
        if !listening && wasListening { stoppedAt = Date() }
        wasListening = listening
        dot.layer?.backgroundColor = (listening ? Self.listening : Self.ready).cgColor

        // Words only where something needs doing; otherwise the voice itself is shown.
        var message: String?
        if collecting {
            message = "文本接收中"
        } else if !listening {
            message = recorder?.hasListened == true ? "语音输入已停止 · 按 ⌥ 开启" : "语音输入未开启 · 按 ⌥ 开启"
        } else if recorder?.isRecording == false, Date().timeIntervalSince(listeningSince) > 0.6 {
            message = "麦克风无法打开 · 未录音"
        }
        status.stringValue = message ?? ""
        status.isHidden = message == nil
        timeline.isHidden = message != nil
        let refused = Date() < refusedUntil
        status.textColor = refused ? Self.listening : NSColor(white: 0.96, alpha: 1)
        layer?.borderColor = Self.listening.cgColor
        layer?.cornerRadius = Glass.height / 2
        layer?.borderWidth = refused ? 2 : 0
        timeline.needsDisplay = true
    }

    /// A mark was tried with the voice off: show why nothing was drawn.
    func refuse() {
        guard !collecting else { return } // marking is over
        if Date() >= refusedUntil { Log.write("mark refused: voice off") }
        refusedUntil = Date().addingTimeInterval(1.2)
        refresh()
    }

    func stop() {
        redraw?.invalidate()
        redraw = nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func textDidChange(_ notification: Notification) {
        observe()
    }

    /// Looked at as well as heard of: uncommitted text changes without any notification.
    private func observe() {
        let text = textView.string
        guard text != seen else { return }
        seen = text
        lastChange = Date()
        insertions.append(.init(length: text.count, time: now(ProcessInfo.processInfo.systemUptime)))
    }

    /// Words have arrived since the voice software last began to record.
    var hasNewWords: Bool { textView.string.count > baseline }

    /// Since the words last changed or the voice software let go, whichever is later.
    var quiet: TimeInterval { Date().timeIntervalSince(max(lastChange, stoppedAt)) }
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
    var canMark: () -> Bool = { true }
    var onRefused: () -> Void = {}
    private var held: (view: NSView, grab: CGSize, start: CGPoint, moved: Bool)?
    private var lastClick: (view: NSView, time: TimeInterval)?

    /// Moves all the controls by the same amount, keeping every one on screen.
    func shiftControls(by delta: CGSize) {
        let all = controls.reduce(CGRect.null) { $0.union($1.frame) }
        guard !all.isNull else { return }
        let dx = min(max(delta.width, -all.minX), bounds.width - all.maxX)
        let dy = min(max(delta.height, -all.minY), bounds.height - all.maxY)
        for control in controls {
            control.setFrameOrigin(CGPoint(x: control.frame.minX + dx, y: control.frame.minY + dy))
            control.subviews.forEach { $0.needsDisplay = true } // the glass shows what is under it
        }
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
        guard canMark() else { return onRefused() }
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
                shiftControls(by: CGSize(width: p.x - control.grab.width - control.view.frame.minX,
                                         height: p.y - control.grab.height - control.view.frame.minY))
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
