import Foundation

public enum Report {
    /// The image path sits alone on its own line: Claude Code turns a pasted image
    /// path into an attachment, and other agents can read the file from it.
    public static func text(marks: [Mark], paired: Paired, imagePath: String) -> String {
        var lines = ["【屏幕标记】截图上的编号与下面一一对应。", imagePath, ""]
        if !paired.overall.isEmpty {
            lines.append("整体说明：" + join(paired.overall))
        }
        for mark in marks.sorted(by: { $0.number < $1.number }) {
            let said = paired.byMark[mark.number].map(join) ?? "（未说明）"
            lines.append("\(mark.number)（\(mark.kind.label)）：\(said)")
        }
        if marks.isEmpty && paired.overall.isEmpty {
            lines.append("（没有识别到语音）")
        }
        return lines.joined(separator: "\n")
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
