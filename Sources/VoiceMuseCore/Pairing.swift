import Foundation
import NaturalLanguage

public struct Sentence: Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(_ text: String, _ start: Double, _ end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct Paired: Sendable, Equatable {
    /// Speech that belongs to no mark.
    public var overall: [Sentence]
    /// Keyed by mark number.
    public var byMark: [Int: [Sentence]]
}

public enum Pairing {
    /// A silence at least this long ends a sentence.
    public static let pause = 0.45
    /// Speech farther than this from every mark goes to the overall notes.
    public static let maxGap = 8.0
    /// People often talk first and draw after, so a following mark counts as closer.
    public static let forwardBias = 0.7

    private static let sentenceEnders: Set<Character> = ["。", "！", "？", "!", "?", "；", ";", "."]
    private static let clauseEnders: Set<Character> = ["，", ",", "、", "：", ":"]

    public static func pair(tokens: [Token], silences: [Interval], marks: [Mark]) -> Paired {
        let units = makeUnits(tokens: tokens, silences: silences)
        var pieces: [(tokens: [Token], mark: Int?)] = []
        for group in split(units, pause: pause, enders: sentenceEnders) {
            let whole = sentence(group)
            let touched = marks.filter { $0.start <= whole.end && $0.end >= whole.start }
            let parts = touched.count >= 2
                ? split(group, pause: pause, enders: sentenceEnders.union(clauseEnders))
                : [group]
            for part in parts {
                var mark = assign(sentence(part), to: marks)
                // A hesitation cut this off mid-sentence: the rest must not drift to
                // the overall notes, nor read as a separate remark.
                if let previous = pieces.last, !endsSentence(previous.tokens) {
                    mark = mark ?? previous.mark
                    if mark == previous.mark {
                        pieces[pieces.count - 1].tokens += part
                        continue
                    }
                }
                pieces.append((part, mark))
            }
        }

        var result = Paired(overall: [], byMark: [:])
        for piece in pieces {
            if let number = piece.mark {
                result.byMark[number, default: []].append(sentence(piece.tokens))
            } else {
                result.overall.append(sentence(piece.tokens))
            }
        }
        return result
    }

    private static func endsSentence(_ tokens: [Token]) -> Bool {
        tokens.last?.text.last { !$0.isWhitespace }.map(sentenceEnders.contains) ?? false
    }

    /// The mark a sentence overlaps most, else the nearest one.
    public static func assign(_ s: Sentence, to marks: [Mark]) -> Int? {
        let overlapping = marks
            .map { (mark: $0, overlap: min(s.end, $0.end) - max(s.start, $0.start)) }
            .filter { $0.overlap > 0 }
        if let best = overlapping.max(by: { $0.overlap < $1.overlap }) { return best.mark.number }

        let near = marks.compactMap { m -> (number: Int, score: Double)? in
            let following = m.start >= s.end
            let gap = max(0, following ? m.start - s.end : s.start - m.end)
            guard gap <= maxGap else { return nil }
            return (m.number, following ? gap * forwardBias : gap)
        }
        return near.min(by: { $0.score < $1.score })?.number
    }

    /// Merges punctuation into the preceding word and shrinks each word's time range
    /// to its voiced part.
    static func makeUnits(tokens: [Token], silences: [Interval]) -> [Token] {
        var units: [Token] = []
        var prefix = ""
        for token in tokens {
            guard token.text.contains(where: { $0.isLetter || $0.isNumber }) else {
                if units.isEmpty { prefix += token.text } else { units[units.count - 1].text += token.text }
                continue
            }
            let voiced = trim(Interval(token.start, token.end), silences: silences)
            units.append(Token(prefix + token.text, voiced.start, voiced.end))
            prefix = ""
        }
        return units
    }

    /// The longest part of `range` that is not silent.
    static func trim(_ range: Interval, silences: [Interval]) -> Interval {
        var pieces = [range]
        for s in silences {
            pieces = pieces.flatMap { p -> [Interval] in
                if s.end <= p.start || s.start >= p.end { return [p] }
                var out: [Interval] = []
                if s.start > p.start { out.append(Interval(p.start, s.start)) }
                if s.end < p.end { out.append(Interval(s.end, p.end)) }
                return out
            }
        }
        return pieces.max(by: { $0.end - $0.start < $1.end - $1.start }) ?? range
    }

    /// Splits at pauses and punctuation, but never inside a word: a cut that falls
    /// inside a word moves to the end of that word.
    static func split(_ units: [Token], pause: Double, enders: Set<Character>) -> [[Token]] {
        guard !units.isEmpty else { return [] }
        let boundaries = wordBoundaries(units)
        var groups: [[Token]] = []
        var current: [Token] = []
        var pending = false
        var offset = 0
        for (i, unit) in units.enumerated() {
            current.append(unit)
            offset += unit.text.utf16.count
            guard i + 1 < units.count else { break }
            let last = unit.text.last { !$0.isWhitespace }
            if units[i + 1].start - unit.end >= pause || last.map(enders.contains) == true {
                pending = true
            }
            // A phrase never starts with a particle: "画 | 的" stays together.
            let particle = units[i + 1].text.first { !$0.isWhitespace }.map("的了呢吗吧啊呀嘛".contains) == true
            if pending && !particle && boundaries.contains(offset) {
                groups.append(current)
                current = []
                pending = false
            }
        }
        groups.append(current)
        return groups
    }

    /// UTF-16 offsets in the joined text where it is safe to cut.
    private static func wordBoundaries(_ units: [Token]) -> Set<Int> {
        let text = units.map(\.text).joined()
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.simplifiedChinese)
        var inside = Set<Int>()
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let r = NSRange(range, in: text)
            if r.length > 1 { inside.formUnion((r.location + 1)..<(r.location + r.length)) }
            return true
        }
        return Set(0...text.utf16.count).subtracting(inside)
    }

    private static func sentence(_ group: [Token]) -> Sentence {
        Sentence(group.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines),
                 group.first?.start ?? 0, group.last?.end ?? 0)
    }
}
