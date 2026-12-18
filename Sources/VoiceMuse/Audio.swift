import AVFoundation
import Speech
import VoiceMuseCore

final class Recorder {
    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private let lock = NSLock()
    private var firstSampleTime: Double?
    private var requestedAt: Double = 0

    /// System-uptime seconds of the first recorded sample; NSEvent timestamps use the same clock.
    var startTime: Double {
        lock.lock(); defer { lock.unlock() }
        return firstSampleTime ?? requestedAt
    }

    func start(to url: URL) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "VoiceMuse", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有可用的麦克风"])
        }
        file = try AVAudioFile(forWriting: url, settings: format.settings,
                               commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        requestedAt = ProcessInfo.processInfo.systemUptime
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, when in
            guard let self else { return }
            lock.lock(); defer { lock.unlock() }
            if firstSampleTime == nil, when.isHostTimeValid {
                firstSampleTime = AVAudioTime.seconds(forHostTime: when.hostTime)
            }
            try? file?.write(from: buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock(); defer { lock.unlock() }
        file = nil // closes the file
    }
}

/// On-device recognition with the system SpeechAnalyzer. Audio never leaves the Mac;
/// only the language model itself is downloaded from Apple, once.
enum Transcriber {
    private static func makeModule() -> SpeechTranscriber {
        SpeechTranscriber(locale: Config.locale, transcriptionOptions: [], reportingOptions: [],
                          attributeOptions: [.audioTimeRange])
    }

    static func installModelIfNeeded() async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [makeModule()]) {
            try await request.downloadAndInstall()
        }
    }

    static func tokens(of url: URL) async throws -> [Token] {
        try await installModelIfNeeded()
        let module = makeModule()
        let analyzer = SpeechAnalyzer(modules: [module])
        let collect = Task {
            var tokens: [Token] = []
            for try await result in module.results {
                for run in result.text.runs {
                    let text = String(result.text[run.range].characters)
                    if let range = run.audioTimeRange {
                        tokens.append(Token(text, range.start.seconds, range.end.seconds))
                    } else if !tokens.isEmpty {
                        tokens[tokens.count - 1].text += text
                    }
                }
            }
            return tokens
        }
        let file = try AVAudioFile(forReading: url)
        if let last = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collect.value
    }

    /// First channel of the recording, for pause detection.
    static func samples(of url: URL) throws -> ([Float], Double) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        var samples: [Float] = []
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else { return ([], 1) }
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        }
        return (samples, format.sampleRate)
    }
}
