import AppKit
import Carbon.HIToolbox
import VoiceMuseCore

/// Global chord hotkeys through Carbon; needs no permission.
final class HotKeys {
    private var actions: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<HotKeys>.fromOpaque(userData!).takeUnretainedValue().actions[id.id]?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    @discardableResult
    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        unregister(id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: 0x564D_524B, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        actions[id] = action
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        actions[id] = nil
    }
}

/// Watches for a lone tap of the trigger modifier. Events from other apps arrive
/// only once Accessibility has been granted.
final class TapMonitor {
    private let key = Settings.triggerKey
    private lazy var detector = TapDetector(keyCode: key.keyCode)
    private var monitors: [Any] = []
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        start()
    }

    /// Global monitors created before the permission was granted stay deaf, so
    /// this is called again once it is.
    func start() {
        monitors.forEach(NSEvent.removeMonitor)
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] in self?.handle($0) },
            NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] in
                self?.handle($0)
                return $0
            },
        ].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func handle(_ event: NSEvent) {
        guard event.type == .flagsChanged else {
            detector.interrupt()
            return
        }
        let flags = event.modifierFlags
        let down = flags.rawValue & key.flag != 0
        let held = flags.intersection([.command, .option, .control, .shift])
        let alone = down ? held.subtracting([.command, .option, .control]).isEmpty && held.rawValue.nonzeroBitCount == 1
                         : held.isEmpty
        if detector.modifierChanged(keyCode: event.keyCode, down: down, alone: alone, at: event.timestamp) {
            action()
        }
    }
}

/// Hears the trigger before voice software can keep it to itself while marking. Such
/// software swallows the press that ends its dictation in a tap at the keyboard, so
/// neither the monitors above nor the system's key state ever learn of it. A listening
/// tap put in front of theirs does.
final class KeyTap {
    private let key = Settings.triggerKey
    private lazy var detector = TapDetector(keyCode: key.keyCode)
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var retired: [(CFMachPort, CFRunLoopSource?)] = []
    private var timer: Timer?
    private var knownTaps: Set<UInt32> = []
    private let action: () -> Void
    /// ⌥ starts the voice software, so words may still be on their way.
    private(set) var sawOption = false

    init(action: @escaping () -> Void) {
        self.action = action
        install()
        // Voice software may put a new tap in front once it starts listening.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, !Self.swallowingTaps().isSubset(of: knownTaps) else { return }
            install()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        retire()
        discardRetired()
    }

    deinit { stop() }

    private func install() {
        retire()
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]
        port = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) },
            callback: { _, type, event, info in
                Unmanaged<KeyTap>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        knownTaps = Self.swallowingTaps()
        guard let port else { return NSLog("VoiceMuse: key tap unavailable") }
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.discardRetired() }
    }

    private func retire() {
        if let port { retired.append((port, source)) }
        (port, source) = (nil, nil)
    }

    private func discardRetired() {
        for (port, source) in retired {
            CGEvent.tapEnable(tap: port, enable: false)
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMachPortInvalidate(port)
        }
        retired = []
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return
        }
        guard type == .flagsChanged else { return detector.interrupt() }
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        if Int(code) == kVK_Option || Int(code) == kVK_RightOption, !sawOption {
            sawOption = true
            Log.write("option pressed")
        }
        let down = event.flags.rawValue & UInt64(key.flag) != 0
        let held = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        let alone = down ? !held.contains(.maskShift) && held.rawValue.nonzeroBitCount == 1 : held.isEmpty
        if code == key.keyCode { NSLog("VoiceMuse: trigger %@ while marking", down ? "down" : "up") }
        // Not the event's own time: at this level a real keyboard stamps it in other units.
        if detector.modifierChanged(keyCode: code, down: down, alone: alone,
                                    at: ProcessInfo.processInfo.systemUptime) {
            action()
        }
    }

    /// Taps at the keyboard that are able to keep a key from everyone behind them.
    private static func swallowingTaps() -> Set<UInt32> {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &list, &count)
        return Set(list.prefix(Int(count))
            .filter { $0.tapPoint == .cghidEventTap && $0.options == .defaultTap }
            .map(\.eventTapID))
    }
}
