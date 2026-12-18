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
