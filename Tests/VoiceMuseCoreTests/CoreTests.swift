import AppKit
import Testing
@testable import VoiceMuseCore

private func box(_ n: Int, _ start: Double, _ end: Double) -> Mark {
    Mark(number: n, kind: .box, from: .zero, to: CGPoint(x: 50, y: 50), start: start, end: end)
}

/// One token per character, `step` seconds each, starting at `at`.
private func say(_ text: String, at: Double, step: Double = 0.2) -> [Token] {
    text.enumerated().map { i, c in Token(String(c), at + Double(i) * step, at + Double(i + 1) * step) }
}

@Suite struct PairingTests {
    @Test func noMarksMeansOverallNotes() {
        let p = Pairing.pair(tokens: say("整体太挤了。", at: 0), silences: [], marks: [])
        #expect(p.overall.map(\.text) == ["整体太挤了。"])
        #expect(p.byMark.isEmpty)
    }

    @Test func talkWhileDrawing() {
        let tokens = say("这个不好看。", at: 1) + say("这里要改大。", at: 6)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [box(1, 1.2, 2), box(2, 6.2, 7)])
        #expect(p.byMark[1]?.map(\.text) == ["这个不好看。"])
        #expect(p.byMark[2]?.map(\.text) == ["这里要改大。"])
        #expect(p.overall.isEmpty)
    }

    @Test func talkFirstThenDraw() {
        // Spoken closer to the end of box 1 than to nothing, but right before box 2.
        let p = Pairing.pair(tokens: say("这里换掉", at: 4), silences: [], marks: [box(1, 1, 3), box(2, 5.9, 7)])
        #expect(p.byMark[2]?.map(\.text) == ["这里换掉"])
    }

    @Test func farFromEveryMarkIsOverall() {
        let tokens = say("先说一下背景。", at: 0) + say("这个删掉。", at: 30)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [box(1, 30, 31)])
        #expect(p.overall.map(\.text) == ["先说一下背景。"])
        #expect(p.byMark[1]?.map(\.text) == ["这个删掉。"])
    }

    @Test func pauseSplitsEvenWithoutPunctuation() {
        // The recognizer stretches the token across the silence; the audio shows the pause.
        var tokens = say("按钮太小", at: 0)
        tokens += [Token("颜", 0.8, 2.6)] + say("色不对", at: 2.6)
        let p = Pairing.pair(tokens: tokens, silences: [Interval(0.8, 2.4)], marks: [box(1, 0, 0.8), box(2, 2.5, 3.2)])
        #expect(p.byMark[1]?.map(\.text) == ["按钮太小"])
        #expect(p.byMark[2]?.map(\.text) == ["颜色不对"])
    }

    @Test func neverCutsInsideAWord() {
        // A silence lands between the two characters of 颜色.
        let tokens = [Token("颜", 0, 0.3), Token("色", 1.3, 1.6), Token("不", 1.6, 1.8), Token("对", 1.8, 2.0)]
        let p = Pairing.pair(tokens: tokens, silences: [Interval(0.3, 1.3)], marks: [])
        #expect(!p.overall.contains { $0.text.hasSuffix("颜") || $0.text.hasPrefix("色") })
        #expect(p.overall.map(\.text).joined() == "颜色不对")
    }

    @Test func oneLongSentenceAcrossTwoMarksSplitsAtComma() {
        let tokens = say("这个地方不好，", at: 0) + say("这里要这么改", at: 1.4)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [box(1, 0.2, 1.0), box(2, 1.6, 2.4)])
        #expect(p.byMark[1]?.map(\.text) == ["这个地方不好，"])
        #expect(p.byMark[2]?.map(\.text) == ["这里要这么改"])
    }

    @Test func shortHesitationDoesNotSplitAcrossMarks() {
        let tokens = say("放点文字", at: 0) + say("过来", at: 1.1)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [box(1, 0.1, 0.6), box(2, 1.2, 1.4)])
        #expect((p.byMark[1] ?? []).map(\.text) + (p.byMark[2] ?? []).map(\.text) == ["放点文字过来"])
    }

    @Test func neverStartsAPhraseWithAParticle() {
        let tokens = say("这个细胞画", at: 0) + say("的，有点丑", at: 1.7)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [])
        #expect(p.overall.first?.text.hasPrefix("这个细胞画的") == true)
    }

    @Test func hesitationMidSentenceStaysWithItsMark() {
        // "能够……更明显" after a long think: the tail is over maxGap from the box.
        let tokens = say("能够", at: 6) + say("更明显吗？", at: 11)
        let p = Pairing.pair(tokens: tokens, silences: [], marks: [box(1, 0, 1)])
        #expect(p.byMark[1]?.map(\.text) == ["能够更明显吗？"])
        #expect(p.overall.isEmpty)
    }

    @Test func englishTermsStayWhole() {
        let tokens = [Token("把", 0, 0.2), Token(" side", 0.2, 0.5), Token("bar", 1.4, 1.7), Token("收起", 1.7, 2.0)]
        let p = Pairing.pair(tokens: tokens, silences: [Interval(0.5, 1.4)], marks: [])
        #expect(!p.overall.contains { $0.text.hasSuffix("side") })
    }
}

@Suite struct AlignTests {
    @Test func typedWordsBorrowLocalTiming() {
        // Local recognition got the English term wrong; dictation got it right.
        let local = say("这里的petting太大了", at: 1) + say("整体再紧凑一点", at: 8)
        let typed = "这里的padding太大了。整体再紧凑一点。"
        let merged = Align.merge(typed: typed, local: local, silences: [], insertions: [])
        #expect(merged.map(\.text).joined() == typed)
        let p = Pairing.pair(tokens: merged, silences: [], marks: [box(1, 1, 2), box(2, 8, 9)])
        #expect(p.byMark[1]?.map(\.text) == ["这里的padding太大了。"])
        #expect(p.byMark[2]?.map(\.text) == ["整体再紧凑一点。"])
    }

    @Test func typedTextIsAuthoritative() {
        let local = say("先看一下左边这个导航栏", at: 0) + say("按钮改大", at: 5)
        let merged = Align.merge(typed: "按钮改大", local: local, silences: [], insertions: [])
        #expect(merged.map(\.text).joined() == "按钮改大")
        #expect(merged[0].start >= 5)
    }

    @Test func typedTextThatStoppedPartWayGivesWayToLocal() {
        let local = say("这个标题", at: 0) + say("下面的正文字号偏小需要统一放大一些", at: 3)
        #expect(Align.merge(typed: "这个标题", local: local, silences: [], insertions: []) == local)
    }

    @Test func noTypedTextFallsBackToLocal() {
        let local = say("改大", at: 0)
        #expect(Align.merge(typed: "  ", local: local, silences: [], insertions: []) == local)
    }

    @Test func insertionTimesUsedWhenNothingWasHeardLocally() {
        let merged = Align.merge(typed: "改大删掉", local: [], silences: [],
                                 insertions: [.init(length: 2, time: 2), .init(length: 4, time: 9)])
        #expect(merged.map(\.text).joined() == "改大删掉")
        #expect(merged[0].start < 2 && merged[2].start > 8)
    }
}

@Suite struct PressReportsTests {
    private func acted(_ seen: [(PressReports.Watcher, Double)]) -> [Bool] {
        var reports = PressReports()
        return seen.map { reports.isNewPress(from: $0.0, at: $0.1) }
    }

    @Test func onePressSeenByBothWatchersActsOnce() {
        let result = acted([(.keyTap, 1.0), (.monitor, 1.01), (.keyTap, 1.2), (.monitor, 1.21)])
        #expect(result == [true, false, true, false])
    }

    @Test func pressesSeenByOneWatcherAllCount() {
        let result = acted([(.monitor, 1.0), (.monitor, 1.2), (.keyTap, 3.0)])
        #expect(result == [true, true, true])
    }
}

@Suite struct ContextTests {
    private let deck = WindowInfo(id: 1, pid: 2, app: "PowerPoint", title: "talk",
                                  frame: CGRect(x: 0, y: 0, width: 800, height: 600))
    private let status = [ScreenText("Slide 3 of 11", CGRect(x: 10, y: 580, width: 90, height: 14))]

    @Test func namesTheFileAndPageUnderTheMarks() {
        let line = Context.source(marks: [box(1, 0, 1)], windows: [deck], texts: status,
                                  document: { _ in "/a/talk.pptx" })
        #expect(line == "待改文件：/a/talk.pptx（第 3 页）")
    }

    @Test func fallsBackToTheAppOrTheWebPage() {
        #expect(Context.source(marks: [], windows: [deck], texts: []) == "当前应用：PowerPoint")
        let web = Context.source(marks: [], windows: [deck], texts: [], document: { _ in "https://a.b/c" })
        #expect(web == "当前网页：https://a.b/c")
        #expect(Context.source(marks: [], windows: [], texts: []) == nil)
    }
}

@Suite struct SilenceTests {
    @Test func findsThePauseBetweenTwoBursts() {
        let rate = 16000.0
        func noise(_ seconds: Double, _ amplitude: Float) -> [Float] {
            (0..<Int(seconds * rate)).map { amplitude * sin(Float($0) * 0.3) }
        }
        let audio = noise(1, 0.3) + noise(0.8, 0.002) + noise(1, 0.3)
        let found = Silence.detect(samples: audio, sampleRate: rate)
        #expect(found.count == 1)
        #expect(abs((found.first?.start ?? 0) - 1) < 0.05)
        #expect(abs((found.first?.end ?? 0) - 1.8) < 0.05)
    }

    @Test func flatAudioHasNoPauses() {
        #expect(Silence.detect(samples: Array(repeating: 0, count: 32000), sampleRate: 16000).isEmpty)
    }
}

@Suite struct OutputTests {
    @Test func reportFollowsTheTemplate() {
        let marks = [box(1, 0, 1), box(2, 2, 3)]
        let paired = Paired(overall: [Sentence("整体偏挤", 0, 1)],
                            byMark: [1: [Sentence("字太小", 0, 1), Sentence("改大。", 1, 2)]])
        let text = Report.text(marks: marks, paired: paired, imagePath: "/tmp/x/mark.png",
                               source: "待改文件：/a/talk.pptx")
        #expect(text == """
            按截图编号修改：
            截图位置：/tmp/x/mark.png
            待改文件：/a/talk.pptx
            总体要求：整体偏挤

            ①② 字太小，改大。
            """)
    }

    @Test func silentMarksJoinTheNextRemark() {
        let marks = (1...5).map { box($0, Double($0), Double($0) + 1) }
        let paired = Paired(overall: [], byMark: [1: [Sentence("换颜色", 0, 1)], 4: [Sentence("加标题", 3, 4)],
                                                 5: [Sentence("换图标", 4, 5)]])
        let lines = Report.text(marks: marks, paired: paired, imagePath: "/p.png").components(separatedBy: "\n")
        #expect(lines.suffix(3) == ["① 换颜色", "②③④ 加标题", "⑤ 换图标"])
    }

    @Test func terminalsGetThePathOnItsOwnLine() {
        let text = Report.text(marks: [], paired: Paired(overall: [], byMark: [:]), imagePath: "/p.png")
        #expect(Clipboard.text(text, forBundleID: "com.apple.Terminal").components(separatedBy: "\n").contains("/p.png"))
        #expect(Clipboard.text(text, forBundleID: "com.stablyai.orca") == text)
    }

    @Test func clickMakesNoMarkAndPenKeepsItsPath() {
        let a = CGPoint(x: 10, y: 10)
        #expect(!Mark(number: 1, kind: .box, from: a, to: CGPoint(x: 12, y: 11), start: 0, end: 0).isDeliberate)
        #expect(Mark(number: 1, kind: .arrow, from: a, to: CGPoint(x: 90, y: 60), start: 0, end: 0).isDeliberate)
        // A closed loop ends where it began and still counts.
        let loop = Mark(number: 1, kind: .pen, from: a, to: a, start: 0, end: 1,
                        points: [a, CGPoint(x: 50, y: 0), CGPoint(x: 70, y: 40), a])
        #expect(loop.isDeliberate)
        #expect(loop.rect == CGRect(x: 10, y: 0, width: 60, height: 40))
        #expect(MarkKind.pen.label == "画笔")
    }

    @Test func switchedOffAppsAreNeverPasteTargets() {
        let allowed: Set<String> = ["com.stablyai.orca"]
        #expect(ChatApps.target(origin: "com.openai.chat", recent: "com.stablyai.orca", allowed: allowed)
            == "com.stablyai.orca")
        #expect(ChatApps.target(origin: "com.microsoft.Powerpoint", recent: "com.openai.chat", allowed: allowed) == nil)
    }

    @Test func onlyOldSessionFoldersExpire() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let old = formatter.string(from: now.addingTimeInterval(-8 * 86_400))
        let new = formatter.string(from: now.addingTimeInterval(-6 * 86_400))
        #expect(Retention.expired([old, new, "notes", "20200101"], days: 7, now: now) == [old])
        #expect(Retention.expired([old], days: 0, now: now).isEmpty)
    }

    @Test func imageIsDownscaledAndMarkLandsWhereDrawn() throws {
        let ctx = CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        // Screen is 1500x1000 points; box near the top-left.
        let mark = Mark(number: 1, kind: .box, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 500, y: 300), start: 0, end: 1)
        let data = try #require(Renderer.png(screenshot: ctx.makeImage()!,
                                             pointSize: CGSize(width: 1500, height: 1000), marks: [mark]))
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 1600)
        #expect(rep.pixelsHigh == 1067)
        let scale = 1600.0 / 1500.0
        func isAccent(_ x: Double, _ y: Double) -> Bool {
            let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale))!
            return c.redComponent > 0.7 && c.greenComponent < 0.4
        }
        #expect(isAccent(300, 100)) // top edge
        #expect(isAccent(500, 200)) // right edge
        #expect(!isAccent(300, 200)) // inside stays untouched
        #expect(!isAccent(300, 900)) // not mirrored to the bottom
    }

    @Test func clipboardCarriesImageAndText() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        Clipboard.write(png: Data([1, 2, 3]), text: "1（框）：改大", to: pasteboard)
        #expect(pasteboard.data(forType: .png) == Data([1, 2, 3]))
        #expect(pasteboard.string(forType: .string) == "1（框）：改大")
        Clipboard.write(png: nil, text: "only", to: pasteboard)
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test func terminalsGetTextOnly() {
        #expect(Clipboard.steps(forBundleID: "com.mitchellh.ghostty") == [.text])
        #expect(Clipboard.steps(forBundleID: "com.anthropic.claudefordesktop") == [.image, .text])
        #expect(Clipboard.steps(forBundleID: nil) == [.image, .text])
    }
}

@Suite struct TargetTests {
    @Test func slidesAreNeverTheAutomaticTarget() {
        #expect(ChatApps.target(origin: "com.microsoft.Powerpoint", recent: "com.stablyai.orca") == "com.stablyai.orca")
        #expect(ChatApps.target(origin: "com.anthropic.claudefordesktop", recent: "com.stablyai.orca")
                == "com.anthropic.claudefordesktop")
        #expect(ChatApps.target(origin: "com.microsoft.Powerpoint", recent: nil) == nil)
    }
}

@Suite struct MessengerTests {
    @Test func messengersArePastedIntoOnlyWhenMarkingStartedThere() {
        let wechat = "com.tencent.xinWeChat"
        #expect(ChatApps.target(origin: wechat, recent: "com.stablyai.orca") == wechat)
        #expect(ChatApps.target(origin: "com.microsoft.Powerpoint", recent: wechat) == nil)
        // Added by hand, it is still never the fallback.
        let byHand = ChatApps.bundleIDs.union(["com.tencent.qq"])
        #expect(ChatApps.target(origin: nil, recent: "com.tencent.qq", allowed: byHand) == nil)
        #expect(ChatApps.groups.count == 16)
    }
}

@Suite struct TapTests {
    @Test func loneQuickTapFires() {
        var d = TapDetector(keyCode: 54)
        let r1 = d.modifierChanged(keyCode: 54, down: true, alone: true, at: 1)
        #expect(!r1)
        let r2 = d.modifierChanged(keyCode: 54, down: false, alone: true, at: 1.1)
        #expect(r2)
    }

    @Test func chordLongHoldAndOtherKeyDoNotFire() {
        var d = TapDetector(keyCode: 54)
        _ = d.modifierChanged(keyCode: 54, down: true, alone: true, at: 1)
        d.interrupt() // ⌘C
        let r3 = d.modifierChanged(keyCode: 54, down: false, alone: true, at: 1.1)
        #expect(!r3)
        _ = d.modifierChanged(keyCode: 54, down: true, alone: true, at: 2)
        let r4 = d.modifierChanged(keyCode: 54, down: false, alone: true, at: 3)
        #expect(!r4)
        let r5 = d.modifierChanged(keyCode: 61, down: true, alone: true, at: 4)
        #expect(!r5)
        let r6 = d.modifierChanged(keyCode: 61, down: false, alone: true, at: 4.1)
        #expect(!r6)
    }
}

@Suite struct VoiceGateTests {
    @Test func noMarkingBeforeTheVoiceSoftwareRecords() {
        var gate = VoiceGate()
        gate.update(listening: false, at: 1)
        let allowed = gate.allowsMarking(at: 1)
        #expect(!allowed)
        #expect(!gate.hasListened)
    }

    @Test func markingFollowsTheRecording() {
        var gate = VoiceGate()
        gate.update(listening: true, at: 2)
        let during = gate.allowsMarking(at: 30)
        gate.update(listening: false, at: 31)
        let blink = gate.allowsMarking(at: 31.3)
        gate.update(listening: false, at: 32)
        let stopped = gate.allowsMarking(at: 32)
        #expect(during)
        #expect(blink)
        #expect(!stopped)
        #expect(gate.hasListened)
    }

    private func over(_ elapsed: Double, listening: Bool = false,
                      grown: Bool = false, quiet: Double = 9) -> Bool {
        DictationWait.isOver(elapsed: elapsed, listening: listening, grown: grown, quiet: quiet)
    }

    @Test func oneTapIsAlwaysEnough() {
        #expect(!over(0.5, grown: true, quiet: 0.2))                   // still typing
        #expect(over(0.7, listening: true, grown: true, quiet: 0.7))   // words in, microphone open
        #expect(!over(1.0, listening: true))
        #expect(over(1.2, listening: true))                            // never heard the end
        #expect(!over(2.0))                                            // words may follow the recording
        #expect(over(2.5))
        #expect(over(2.5, listening: true, grown: true, quiet: 0))     // never later than this
    }
}
