import AppKit
import VoiceMuseCore

/// The voice scrolling right to left, with each mark's number set into the waveform at the
/// moment it was drawn. Shows that the voice is heard, whatever the voice software does with
/// its words.
final class TimelineView: NSView {
    /// Seconds into the recording.
    var now: () -> Double = { 0 }
    /// Loudness (RMS) around a moment of the recording.
    var level: (Double, Double) -> Float = { _, _ in 0 }
    var marks: () -> [Mark] = { [] }

    private static let speed = 30.0 // points per second
    private static let step = 5.0 // from one bar to the next
    /// Audio arrives a buffer at a time, so the right edge trails the present.
    private static let delay = 0.1

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let edge = now() - Self.delay
        let right = bounds.width - 2.5
        let numbers = marks().map { (number: $0.number, x: min(right - (edge - $0.start) * Self.speed, right - 7)) }
            .filter { $0.x >= 9 }
        let slice = Self.step / Self.speed
        // Bars stick to their moment, so they slide rather than flicker.
        var index = (edge / slice).rounded(.down)
        while true {
            let time = index * slice
            let x = right - (edge - time) * Self.speed
            if x < 0 { break }
            index -= 1
            // The number has its own room.
            if numbers.contains(where: { abs(x + 1.25 - $0.x) < 14 }) { continue }
            let height = 2.5 + 19 * (time < 0 ? 0 : Self.loudness(level(time, time + slice)))
            NSColor(white: 0.96, alpha: 0.3 + 0.6 * x / right).setFill()
            NSBezierPath(roundedRect: CGRect(x: x, y: bounds.midY - height / 2, width: 2.5, height: height),
                         xRadius: 1.25, yRadius: 1.25).fill()
        }
        for mark in numbers {
            NSColor(white: 0.96, alpha: 1).setFill()
            NSBezierPath(ovalIn: CGRect(x: mark.x - 9, y: bounds.midY - 9, width: 18, height: 18)).fill()
            let number = NSAttributedString(string: "\(mark.number)", attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor(white: 0.11, alpha: 1),
            ])
            let size = number.size()
            number.draw(at: CGPoint(x: mark.x - size.width / 2, y: bounds.midY - size.height / 2))
        }
    }

    /// 0 for a quiet room, 1 for a raised voice.
    private static func loudness(_ rms: Float) -> Double {
        let decibels = 20 * log10(Double(max(rms, 1e-6)))
        return min(max((decibels + 48) / 34, 0), 1)
    }
}
