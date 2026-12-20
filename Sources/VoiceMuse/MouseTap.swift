import AppKit

/// Takes the clicks made while marking before anything else sees them. Some voice software
/// listens for clicks at the keyboard-and-mouse level and drops the words it has not yet
/// committed on the first one, so this has to sit at that level, in front of it.
final class MouseTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var known: Set<UInt32> = []
    private let handle: (CGEventType, CGEvent) -> Bool

    /// `handle` returns true to swallow the event.
    init?(handle: @escaping (CGEventType, CGEvent) -> Bool) {
        self.handle = handle
        guard install() else { return nil }
        // Voice software may put a new tap in front once it starts listening.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, !Self.otherTaps().isSubset(of: known) else { return }
            _ = install()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func install() -> Bool {
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                                    .rightMouseDown, .rightMouseUp, .mouseMoved]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let seen = Self.otherTaps()
        let created = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                let tap = Unmanaged<MouseTap>.fromOpaque(info!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                return tap.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let created else {
            Log.write("mouse tap unavailable")
            return false
        }
        remove()
        known = seen
        port = created
        source = CFMachPortCreateRunLoopSource(nil, created, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    /// Other programs' taps at the same level that hear mouse clicks.
    private static func otherTaps() -> Set<UInt32> {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &list, &count)
        let own = ProcessInfo.processInfo.processIdentifier
        return Set(list.prefix(Int(count))
            .filter { $0.tapPoint == .cghidEventTap && $0.tappingProcess != own
                && $0.eventsOfInterest & (1 << CGEventType.leftMouseDown.rawValue) != 0 }
            .map(\.eventTapID))
    }

    private func remove() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        self.port = nil
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        remove()
    }

    deinit { stop() }
}
