import Foundation

/// Energy-based pause detection. The recognizer's token ranges are contiguous and
/// swallow silences, so pauses have to come from the audio itself.
public enum Silence {
    public static func detect(samples: [Float], sampleRate: Double,
                              minDuration: Double = 0.35) -> [Interval] {
        let frame = max(1, Int(sampleRate * 0.02))
        var levels: [Double] = []
        var i = 0
        while i + frame <= samples.count {
            var sum: Double = 0
            for j in i..<(i + frame) { sum += Double(samples[j]) * Double(samples[j]) }
            levels.append(10 * log10(sum / Double(frame) + 1e-12))
            i += frame
        }
        guard levels.count > 1 else { return [] }

        // Digital silence is time nobody recorded, not how quiet the room is.
        let sorted = levels.filter { $0 > -119 }.sorted()
        guard sorted.count > 1 else { return [] }
        let floor = sorted[sorted.count / 10]
        let peak = sorted[min(sorted.count - 1, sorted.count * 95 / 100)]
        // No usable dynamic range: constant noise or nothing but silence.
        guard peak - floor >= 10 else { return [] }
        let threshold = max(floor + 0.3 * (peak - floor), peak - 35)

        let frameSeconds = Double(frame) / sampleRate
        var result: [Interval] = []
        var runStart: Int?
        for (index, level) in (levels + [peak]).enumerated() {
            if level < threshold {
                if runStart == nil { runStart = index }
            } else if let s = runStart {
                let interval = Interval(Double(s) * frameSeconds, Double(index) * frameSeconds)
                if interval.end - interval.start >= minDuration { result.append(interval) }
                runStart = nil
            }
        }
        return result
    }
}
