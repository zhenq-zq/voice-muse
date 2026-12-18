import AppKit
import ServiceManagement
import VoiceMuseCore

/// The lone modifier that starts and stops marking.
enum TriggerKey: String, CaseIterable {
    case rightCommand, rightOption, rightControl

    var keyCode: UInt16 {
        switch self {
        case .rightCommand: 54
        case .rightOption: 61
        case .rightControl: 62
        }
    }
    /// NX_DEVICER*KEYMASK: tells the right key from the left one.
    var flag: UInt {
        switch self {
        case .rightCommand: 0x10
        case .rightOption: 0x40
        case .rightControl: 0x2000
        }
    }
    var name: String {
        switch self {
        case .rightCommand: "右 ⌘"
        case .rightOption: "右 ⌥"
        case .rightControl: "右 ⌃"
        }
    }
}

enum Settings {
    private static var store: UserDefaults { .standard }

    static var autoPaste: Bool {
        get { store.object(forKey: "autoPaste") as? Bool ?? true }
        set { store.set(newValue, forKey: "autoPaste") }
    }
    /// Seconds the floating result card stays; 0 keeps it until closed.
    static var cardSeconds: Int {
        get { store.integer(forKey: "cardSeconds") }
        set { store.set(newValue, forKey: "cardSeconds") }
    }
    /// Days a session is kept; 0 keeps everything.
    static var retentionDays: Int {
        get { store.object(forKey: "retentionDays") as? Int ?? 30 }
        set { store.set(newValue, forKey: "retentionDays") }
    }
    static var triggerKey: TriggerKey {
        get { store.string(forKey: "triggerKey").flatMap(TriggerKey.init) ?? .rightCommand }
        set { store.set(newValue.rawValue, forKey: "triggerKey") }
    }

    /// The app whose scene the panel shows; nil follows the app in use.
    static var stageApp: String? {
        get { store.string(forKey: "stageApp") }
        set { store.set(newValue, forKey: "stageApp") }
    }

    // MARK: Where results may be pasted

    static var disabledApps: Set<String> {
        get { Set(store.stringArray(forKey: "disabledApps") ?? []) }
        set { store.set(newValue.sorted(), forKey: "disabledApps") }
    }
    /// Bundle identifier to name, for apps the user added.
    static var addedApps: [String: String] {
        get { store.dictionary(forKey: "addedApps") as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: "addedApps") }
    }
    static var allowedApps: Set<String> {
        let off = disabledApps
        return ChatApps.groups.filter { !off.contains($0.name) }
            .reduce(into: Set(addedApps.keys)) { $0.formUnion($1.ids) }
    }
    static var allowedAppCount: Int {
        ChatApps.groups.filter { !disabledApps.contains($0.name) }.count + addedApps.count
    }

    // MARK: Dragged positions of the capsule and the toolbar

    static func offset(of control: String) -> CGSize {
        guard let v = store.array(forKey: "offset.\(control)") as? [Double], v.count == 2 else { return .zero }
        return CGSize(width: v[0], height: v[1])
    }
    static func setOffset(_ offset: CGSize?, of control: String) {
        store.set(offset.map { [Double($0.width), Double($0.height)] }, forKey: "offset.\(control)")
    }

    // MARK: Login item

    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    static func setOpensAtLogin(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    // MARK: Records

    /// Moves sessions past their keeping time to the Trash, where they can still be recovered.
    static func pruneSessions() {
        let manager = FileManager.default
        let names = (try? manager.contentsOfDirectory(atPath: Config.sessionsDirectory.path)) ?? []
        for name in Retention.expired(names, days: retentionDays, now: Date()) {
            try? manager.trashItem(at: Config.sessionsDirectory.appendingPathComponent(name), resultingItemURL: nil)
        }
    }
}
