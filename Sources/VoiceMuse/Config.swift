import AppKit
import Carbon.HIToolbox

enum Config {
    /// Backup chord that works without Accessibility: ⌃⌥A.
    static let chordKeyCode = UInt32(kVK_ANSI_A)
    static let chordModifiers = UInt32(controlKey | optionKey)
    static let chordName = "⌃⌥A"

    /// Only used when the voice software typed nothing: Chinese if the Mac lists it, else the system's.
    static let locale = Locale.preferredLanguages.contains { $0.hasPrefix("zh") }
        ? Locale(identifier: "zh-CN") : Locale.current

    /// Character art for the panel's scenes, kept by the user and never part of the code.
    static let charactersDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".voicemuse/characters", isDirectory: true)

    static let sessionsDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".voicemuse/sessions", isDirectory: true)
}
