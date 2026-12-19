import Foundation

/// Where a result may be pasted automatically. Anything else (slides, documents,
/// browsers being annotated) is never pasted into without the user clicking.
public enum ChatApps {
    /// What the settings list can switch on and off.
    public static let groups: [(name: String, ids: Set<String>)] = [
        ("终端", Clipboard.terminals),
        ("Orca", ["com.stablyai.orca"]),
        ("Claude", ["com.anthropic.claudefordesktop"]),
        // The Codex app became ChatGPT; the earlier ChatGPT app lives on as Classic.
        ("ChatGPT", ["com.openai.codex", "com.openai.chat"]),
        ("Cursor", ["com.todesktop.230313mzl4w4u92"]),
        ("Gemini", ["com.google.GeminiMacOS"]),
        ("豆包", ["com.bot.neotix.doubao"]),
        ("千问", ["com.alibaba.tongyi"]),
        ("DeepSeek", ["com.deepseek.dsh"]),
        ("元宝", ["com.tencent.yuanbao"]),
        ("Kimi", ["com.moonshot.kimichat"]),
        ("微信", ["com.tencent.xinWeChat"]),
        ("飞书", ["com.electron.lark", "com.larksuite.larkApp"]),
        ("钉钉", ["com.alibaba.DingTalkMac"]),
        ("Slack", ["com.tinyspeck.slackmacgap"]),
        ("iMessage", ["com.apple.MobileSMS"]),
    ]

    /// Chats with people. Pasted into only when marking started there, so a screenshot
    /// never lands in someone's conversation just because it was the last one used.
    /// Includes ones that are not in the list above but may be added by hand.
    public static let messengers: Set<String> = [
        "com.tencent.xinWeChat", "com.electron.lark", "com.larksuite.larkApp",
        "com.tinyspeck.slackmacgap", "com.apple.MobileSMS",
        "com.tencent.WeWorkMac", "com.tencent.qq", "com.alibaba.DingTalkMac",
    ]

    public static let bundleIDs: Set<String> = groups.reduce(into: []) { $0.formUnion($1.ids) }

    public static func isChat(_ bundleID: String?, allowed: Set<String> = bundleIDs) -> Bool {
        bundleID.map(allowed.contains) ?? false
    }

    /// Whether this app may receive a result while the session started somewhere else.
    public static func isFallback(_ bundleID: String?, allowed: Set<String> = bundleIDs) -> Bool {
        isChat(bundleID, allowed: allowed) && !messengers.contains(bundleID ?? "")
    }

    /// The app the session started in if it is a chat, else the chat used last.
    public static func target(origin: String?, recent: String?, allowed: Set<String> = bundleIDs) -> String? {
        if isChat(origin, allowed: allowed) { return origin }
        return isFallback(recent, allowed: allowed) ? recent : nil
    }
}
