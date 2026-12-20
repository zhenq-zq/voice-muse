import CoreAudio
import Foundation

/// Which other programs that could be the voice software are recording right now.
/// Asking needs no permission.
enum VoiceMic {
    struct User {
        var pid: pid_t
        var bundleID: String
    }

    static func users() -> [User] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return objects.compactMap { object in
            guard number(object, kAudioProcessPropertyIsRunningInput) != 0 else { return nil }
            let pid = number(object, kAudioProcessPropertyPID)
            guard pid != own else { return nil }
            let bundleID = string(object, kAudioProcessPropertyBundleID)
            // macOS's own speech daemon listens along with whoever records (ours included),
            // which would hold the microphone open for good.
            if bundleID.hasPrefix("com.apple."), !bundleID.contains("inputmethod") { return nil }
            return User(pid: pid, bundleID: bundleID)
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Int32 {
        var property = address(selector)
        var value: Int32 = 0
        var size = UInt32(MemoryLayout<Int32>.size)
        AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value)
        return value
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
