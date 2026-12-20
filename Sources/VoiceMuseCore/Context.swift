import CoreGraphics
import Foundation

/// A line of text read off the screenshot, in screen points with a top-left origin.
public struct ScreenText: Sendable, Equatable {
    public var text: String
    public var box: CGRect

    public init(_ text: String, _ box: CGRect) {
        self.text = text
        self.box = box
    }
}

/// An on-screen window at the moment of the screenshot, in the same coordinates as the marks.
public struct WindowInfo: Sendable, Equatable {
    public var id: UInt32
    public var pid: Int32
    public var app: String
    public var title: String
    public var frame: CGRect

    public init(id: UInt32, pid: Int32, app: String, title: String, frame: CGRect) {
        self.id = id
        self.pid = pid
        self.app = app
        self.title = title
        self.frame = frame
    }
}

/// Says what is to be changed, so the reader of the message can open it.
public enum Context {
    /// One line about the window most marks sit in, or the front one without marks.
    /// `windows` run front to back. `document` names the file or page a window shows.
    public static func source(marks: [Mark], windows: [WindowInfo], texts: [ScreenText],
                              document: (WindowInfo) -> String? = { _ in nil }) -> String? {
        let under = marks.compactMap { mark -> WindowInfo? in
            let spot = mark.kind == .arrow ? mark.to : CGPoint(x: mark.rect.midX, y: mark.rect.midY)
            return windows.first { $0.frame.contains(spot) }
        }
        let counts = Dictionary(grouping: under, by: \.id).mapValues(\.count)
        guard let window = under.max(by: { counts[$0.id, default: 0] < counts[$1.id, default: 0] })
                ?? windows.first else { return nil }

        let inside = texts.filter { window.frame.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        let page = page(in: inside).map { "（\($0)）" } ?? ""
        guard let file = document(window) else { return "当前应用：\(window.app)\(page)" }
        return (file.hasPrefix("/") ? "待改文件：" : "当前网页：") + file + page
    }

    /// The page number an office app writes in its status bar.
    public static func page(in texts: [ScreenText]) -> String? {
        let patterns = [#"(?:Slide|Page)\s*(\d+)\s*of\s*\d+"#, #"(?:幻灯片|页面)\s*(\d+)\s*[/／]\s*\d+"#]
        for text in texts {
            for pattern in patterns {
                guard let found = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
                    .firstMatch(in: text.text, range: NSRange(text.text.startIndex..., in: text.text)),
                    let page = Range(found.range(at: 1), in: text.text) else { continue }
                return "第 \(text.text[page]) 页"
            }
        }
        return nil
    }
}
