import Foundation

public enum Report {
    public static let imageLabel = "截图位置："

    /// The message that goes with the picture. `source` says what is to be changed.
    public static func text(marks: [Mark], paired: Paired, imagePath: String, source: String? = nil) -> String {
        var lines = [marks.isEmpty ? "依据截图修改：" : "按截图编号修改：", imageLabel + imagePath]
        if let source { lines.append(source) }
        if !paired.overall.isEmpty {
            lines.append("总体要求：" + join(paired.overall))
        }
        if !marks.isEmpty { lines.append("") }

        // Several marks are often one remark: those drawn without a word go with the next one said.
        var groups: [(numbers: [Int], said: String?)] = []
        var silent: [Int] = []
        for mark in marks.sorted(by: { $0.number < $1.number }) {
            if let sentences = paired.byMark[mark.number] {
                groups.append((silent + [mark.number], join(sentences)))
                silent = []
            } else {
                silent.append(mark.number)
            }
        }
        if !silent.isEmpty {
            if groups.isEmpty {
                groups.append((silent, nil))
            } else {
                groups[groups.count - 1].numbers += silent
            }
        }
        for group in groups {
            let said = group.said ?? (paired.overall.isEmpty ? "（无说明）" : "见总体要求")
            lines.append(group.numbers.map(circled).joined() + " " + said)
        }

        if marks.isEmpty && paired.overall.isEmpty {
            lines.append("（未识别到语音）")
        }
        return lines.joined(separator: "\n")
    }

    /// ① to ⑳, as drawn on the picture.
    private static func circled(_ number: Int) -> String {
        guard (1...20).contains(number), let scalar = Unicode.Scalar(0x2460 + number - 1) else { return "(\(number))" }
        return String(scalar)
    }

    private static func join(_ sentences: [Sentence]) -> String {
        sentences.map(\.text).reduce("") { acc, next in
            if acc.isEmpty { return next }
            // Sentences cut at a pause may have no punctuation of their own.
            let punctuated = acc.last.map { "。！？!?；;，,、：:.".contains($0) } ?? false
            return acc + (punctuated ? "" : "，") + next
        }
    }
}
