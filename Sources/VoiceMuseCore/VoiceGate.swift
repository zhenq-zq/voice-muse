import Foundation

/// Marks may only be made while the voice software is recording, so nothing is drawn
/// that nobody hears.
public struct VoiceGate: Sendable {
    /// Rides over a microphone that drops out for an instant.
    public static let grace = 0.6
    private var listening = false
    private var heldUntil: Double?
    /// The voice software has recorded at least once in this session.
    public private(set) var hasListened = false

    public init() {}

    public mutating func update(listening now: Bool, at time: Double) {
        if now {
            hasListened = true
        } else if listening {
            heldUntil = time
        }
        listening = now
    }

    public func allowsMarking(at time: Double) -> Bool {
        listening || heldUntil.map { time - $0 < Self.grace } == true
    }
}

/// After marking ends, how long to stay up for the voice software's words. Nobody should
/// have to press again: past this the Mac's own recognition stands in.
public enum DictationWait {
    public static let limit = 2.5

    /// `grown`: words have arrived since the last recording began. `quiet`: seconds since
    /// the text last changed or the recording ended.
    public static func isOver(elapsed: Double, listening: Bool, grown: Bool, quiet: Double) -> Bool {
        if elapsed >= limit { return true }
        if grown { return quiet > 0.6 }
        // Still recording this long after the end with nothing shown: it did not hear the end.
        return listening && elapsed >= 1.2
    }
}
