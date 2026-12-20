import AppKit
import VoiceMuseCore

struct Output {
    var png: Data
    var text: String
    var folder: URL
    var heardSpeech: Bool
    /// What the on-device recognizer heard, kept for troubleshooting.
    var local: [Token] = []
    var silences: [Interval] = []
}

/// Screenshot + marks + audio -> numbered image and matching text on disk.
/// Also used by the `--process` command line mode.
enum Pipeline {
    /// `typed` is what a dictation input method put into the overlay, if anything.
    static func run(screenshot: CGImage, pointSize: CGSize, marks: [Mark], audio: URL?, folder: URL,
                    typed: String = "", insertions: [Align.Insertion] = [],
                    windows: [WindowInfo] = []) async throws -> Output {
        let imageURL = folder.appendingPathComponent("mark.png")
        guard let png = Renderer.png(screenshot: screenshot, pointSize: pointSize, marks: marks) else {
            throw NSError(domain: "VoiceMuse", code: 2, userInfo: [NSLocalizedDescriptionKey: "截图合成失败"])
        }
        try png.write(to: imageURL)

        // Read the words while the recording is transcribed.
        async let words = marks.isEmpty ? [] : ScreenContext.texts(in: screenshot, pointSize: pointSize)

        var tokens: [Token] = []
        var silences: [Interval] = []
        var failure: Error?
        if let audio {
            do {
                tokens = try await Transcriber.tokens(of: audio)
                let (samples, rate) = try Transcriber.samples(of: audio)
                silences = Silence.detect(samples: samples, sampleRate: rate)
            } catch {
                failure = error
            }
        }
        let local = tokens
        tokens = Align.merge(typed: typed, local: tokens, silences: silences, insertions: insertions)
        let paired = Pairing.pair(tokens: tokens, silences: silences, marks: marks)
        let source = Context.source(marks: marks, windows: windows, texts: await words,
                                    document: ScreenContext.document(of:))
        var text = Report.text(marks: marks, paired: paired, imagePath: imageURL.path, source: source)
        if let failure {
            text += "\n（语音识别失败：\(failure.localizedDescription)；录音保存于 \(audio?.path ?? "")）"
        }
        try text.write(to: folder.appendingPathComponent("mark.md"), atomically: true, encoding: .utf8)
        return Output(png: png, text: text, folder: folder, heardSpeech: !tokens.isEmpty,
                      local: local, silences: silences)
    }
}
