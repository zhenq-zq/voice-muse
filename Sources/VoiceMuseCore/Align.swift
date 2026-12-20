import Foundation

/// Gives timestamps to text typed by the installed input method's dictation (e.g.
/// Doubao) by matching it against the on-device transcript. Typed text is
/// authoritative: the local words are only a clock.
public enum Align {
    public struct Insertion: Sendable {
        /// Length of the text field after this change, in characters.
        public var length: Int
        public var time: Double

        public init(length: Int, time: Double) {
            self.length = length
            self.time = time
        }
    }

    private static let charSeconds = 0.15
    /// Dictated text shows up a little after the words were spoken.
    private static let typingLag = 0.6

    public static func merge(typed: String, local: [Token], silences: [Interval],
                             insertions: [Insertion]) -> [Token] {
        let chars = Array(typed.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !chars.isEmpty else { return local }
        let leading = typed.prefix { $0.isWhitespace }.count

        // Local transcript, one entry per letter or digit, with silences removed.
        var heard: [(key: String, start: Double, end: Double)] = []
        for token in local {
            let letters = token.text.filter { $0.isLetter || $0.isNumber }
            guard !letters.isEmpty else { continue }
            let voiced = Pairing.trim(Interval(token.start, token.end), silences: silences)
            let step = (voiced.end - voiced.start) / Double(letters.count)
            for (i, c) in letters.enumerated() {
                heard.append((c.lowercased(), voiced.start + Double(i) * step,
                              voiced.start + Double(i + 1) * step))
            }
        }

        let keys = chars.map { $0.isLetter || $0.isNumber ? $0.lowercased() : "" }
        if stoppedPartWay(keys.filter { !$0.isEmpty }, heard: heard.map(\.key)) { return local }
        let matches = commonSubsequence(keys, heard.map(\.key))
        guard !matches.isEmpty else {
            return timedByInsertion(chars, offset: leading, insertions: insertions)
        }

        var times = [Interval?](repeating: nil, count: chars.count)
        for (i, j) in matches { times[i] = Interval(heard[j].start, heard[j].end) }
        fillGaps(&times, chars: chars)
        return zip(chars, times).map { Token(String($0), $1!.start, $1!.end) }
    }

    /// An input method that gave up: it typed only how the speech began, and much more followed.
    private static func stoppedPartWay(_ typed: [String], heard: [String]) -> Bool {
        guard typed.count * 2 < heard.count, heard.count - typed.count >= 10 else { return false }
        let beginning = Array(heard.prefix(typed.count * 2))
        return commonSubsequence(typed, beginning).count * 3 >= typed.count * 2
    }

    /// Unmatched characters hug the matched neighbor on their side of the last
    /// sentence break, so that pauses between sentences survive.
    private static func fillGaps(_ times: inout [Interval?], chars: [Character]) {
        var i = 0
        while i < chars.count {
            guard times[i] == nil else { i += 1; continue }
            var j = i
            while j < chars.count && times[j] == nil { j += 1 }
            let before = i > 0 ? times[i - 1]!.end : nil
            let after = j < chars.count ? times[j]!.start : nil
            var split = j
            if before == nil {
                split = i
            } else if after != nil,
                      let stop = (i..<j).last(where: { "。！？!?；;".contains(chars[$0]) }) {
                split = stop + 1
            }
            var t = before ?? 0
            for k in i..<split {
                let end = min(t + charSeconds, after ?? .infinity)
                times[k] = Interval(t, max(t, end))
                t = max(t, end)
            }
            var back = after ?? t
            for k in stride(from: j - 1, through: split, by: -1) {
                let start = max(back - charSeconds, t)
                times[k] = Interval(min(start, back), back)
                back = min(start, back)
            }
            i = j
        }
    }

    private static func timedByInsertion(_ chars: [Character], offset: Int,
                                         insertions: [Insertion]) -> [Token] {
        var previous = 0.0
        return chars.enumerated().map { i, c in
            let arrived = insertions.first { $0.length > i + offset }?.time ?? insertions.last?.time ?? 0
            let start = max(previous, arrived - typingLag)
            previous = start
            return Token(String(c), start, start)
        }
    }

    /// Longest common subsequence as index pairs; empty keys never match.
    static func commonSubsequence(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return [] }
        var length = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        let width = m + 1
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                length[i * width + j] = !a[i].isEmpty && a[i] == b[j]
                    ? length[(i + 1) * width + j + 1] + 1
                    : max(length[(i + 1) * width + j], length[i * width + j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0, j = 0
        while i < n && j < m {
            if !a[i].isEmpty && a[i] == b[j] && length[i * width + j] == length[(i + 1) * width + j + 1] + 1 {
                pairs.append((i, j))
                i += 1
                j += 1
            } else if length[(i + 1) * width + j] >= length[i * width + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }
}
