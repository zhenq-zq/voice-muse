import Foundation

/// Recognizes a modifier key pressed and released on its own.
public struct TapDetector {
    public let keyCode: UInt16
    public var maxHold = 0.4
    private var pressedAt: Double?

    public init(keyCode: UInt16) { self.keyCode = keyCode }

    /// Feed every modifier change. `down` is the state of the watched key,
    /// `alone` means no other modifier is held. Returns true when a tap completes.
    public mutating func modifierChanged(keyCode: UInt16, down: Bool, alone: Bool, at time: Double) -> Bool {
        guard keyCode == self.keyCode, alone else {
            pressedAt = nil
            return false
        }
        if down {
            pressedAt = time
            return false
        }
        defer { pressedAt = nil }
        guard let pressedAt else { return false }
        return time - pressedAt <= maxHold
    }

    /// Any key or mouse press while the key is held means it was not a tap.
    public mutating func interrupt() { pressedAt = nil }
}
