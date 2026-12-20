import AppKit

public enum PasteStep: Equatable, Sendable {
    case image, text
}

public enum Clipboard {
    /// Terminals take text only; Claude Code attaches the image from the path in it.
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "com.github.wez.wezterm", "dev.warp.Warp-Stable",
        "org.alacritty",
    ]

    /// Chat boxes often accept only one clipboard type per paste, so the image and
    /// the text are pasted one after the other.
    public static func steps(forBundleID id: String?) -> [PasteStep] {
        if let id, terminals.contains(id) { return [.text] }
        return [.image, .text]
    }

    /// A terminal gets only the text, and Claude Code there attaches the picture
    /// from a path that stands alone on its line.
    public static func text(_ text: String, forBundleID id: String?) -> String {
        guard let id, terminals.contains(id) else { return text }
        return text.replacingOccurrences(of: "\n" + Report.imageLabel, with: "\n" + Report.imageLabel + "\n")
    }

    public static func write(png: Data?, text: String?, to pasteboard: NSPasteboard = .general) {
        let item = NSPasteboardItem()
        if let png { item.setData(png, forType: .png) }
        if let text { item.setString(text, forType: .string) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }
}
