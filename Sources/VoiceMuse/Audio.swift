import AVFoundation
import Speech
import VoiceMuseCore

/// Records only while the voice software does, so Voice Muse never holds the microphone on
/// its own. The file follows the marking session's clock, with silence in the gaps.
final class Recorder: @unchecked Sendable {
    /// System-uptime seconds at which marking began; NSEvent timestamps use the same clock.
    let startTime = ProcessInfo.processInfo.systemUptime
    private let url: URL
    private var engine: AVAudioEngine?
    private var timer: DispatchSourceTimer?
    private let asking = DispatchQueue(label: "local.voicemark.mic", qos: .userInitiated)
    /// Already recording when marking began and not an input method, such as a call.
    private var bystanders: Set<pid_t> = []
    private var lastWanted = 0.0
    /// The voice software has the microphone open right now.
    private(set) var isListening = false
    private var gate = VoiceGate()
    /// When the voice software recorded, in seconds of marking: [start, end].
    private(set) var voiceSpans: [[Double]] = []
    /// Marking is allowed only while this holds.
    var allowsMarking: Bool { gate.allowsMarking(at: ProcessInfo.processInfo.systemUptime) }
    var hasListened: Bool { gate.hasListened }
    /// False while the voice software records and Voice Muse cannot.
    var isRecording: Bool { engine?.isRunning == true }
    /// Outlasts the voice software a little, so the end of the last word is not cut.
    private static let tail = 0.5

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var written: AVAudioFramePosition = 0
    private var needsAlignment = false
    /// Mean square of every `slice` of the recording so far, for the timeline.
    private var levels: [Float] = []
    private var sum: Float = 0
    private var count = 0
    private static let slice = 0.02

    init(url: URL) {
        self.url = url
    }

    /// Whether anything was recorded at all.
    var hasAudio: Bool {
        lock.lock(); defer { lock.unlock() }
        return written > 0
    }

    func start() {
        bystanders = Set(VoiceMic.users()
            .filter { !$0.bundleID.localizedCaseInsensitiveContains("inputmethod") }
            .map(\.pid))
        follow(VoiceMic.users())
        // Asking CoreAudio is slow enough to hold up key presses, so ask off the main thread.
        let timer = DispatchSource.makeTimerSource(queue: asking)
        timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
        timer.setEventHandler { [weak self] in
            let users = VoiceMic.users()
            DispatchQueue.main.async {
                guard let self, self.timer != nil else { return }
                self.follow(users)
            }
        }
        timer.resume()
        self.timer = timer
    }

    private func follow(_ users: [VoiceMic.User]) {
        bystanders.formIntersection(users.map(\.pid))
        let now = ProcessInfo.processInfo.systemUptime
        let speaking = users.filter { !bystanders.contains($0.pid) }
        let wasListening = isListening
        isListening = !speaking.isEmpty
        gate.update(listening: isListening, at: now)
        if isListening != wasListening {
            if isListening {
                voiceSpans.append([now - startTime, now - startTime])
            }
            Log.write(isListening ? "voice on \(speaking.map(\.bundleID).joined(separator: ","))" : "voice off")
        }
        if isListening, !voiceSpans.isEmpty { voiceSpans[voiceSpans.count - 1][1] = now - startTime }
        if isListening {
            lastWanted = now
            if engine?.isRunning != true { open() }
        } else if engine != nil, now - lastWanted > Self.tail {
            close()
        }
    }

    private func open() {
        close()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        do {
            lock.lock()
            defer { lock.unlock() }
            if file == nil {
                file = try AVAudioFile(forWriting: url, settings: format.settings,
                                       commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            }
            needsAlignment = true
        } catch {
            NSLog("VoiceMuse: cannot write the recording: %@", error.localizedDescription)
            return
        }
        // Headphones may have changed the device's format since the file was started.
        guard let target = file?.processingFormat else { return }
        let converter = format == target ? nil : AVAudioConverter(from: format, to: target)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, when in
            self?.write(buffer, converter: converter, at: when)
        }
        engine.prepare()
        do {
            try engine.start()
            self.engine = engine
        } catch {
            NSLog("VoiceMuse: cannot record: %@", error.localizedDescription)
            Log.write("cannot record: \(error.localizedDescription)")
            input.removeTap(onBus: 0)
        }
    }

    private func write(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter?, at when: AVAudioTime) {
        lock.lock(); defer { lock.unlock() }
        guard let file else { return }
        if needsAlignment, when.isHostTimeValid {
            needsAlignment = false
            let offset = AVAudioTime.seconds(forHostTime: when.hostTime) - startTime
            pad(to: AVAudioFramePosition(offset * file.processingFormat.sampleRate))
        }
        var samples = buffer
        if let converter {
            let ratio = file.processingFormat.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                   frameCapacity: capacity) else { return }
            var fed = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = fed ? .noDataNow : .haveData
                defer { fed = true }
                return fed ? nil : buffer
            }
            samples = converted
        }
        append(samples)
    }

    /// Silence up to `position`, for the time nobody was recording.
    private func pad(to position: AVAudioFramePosition) {
        guard let format = file?.processingFormat else { return }
        while written < position {
            let frames = AVAudioFrameCount(min(position - written, 48000))
            guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            silence.frameLength = frames
            for channel in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
                if let data = channel.mData { memset(data, 0, Int(channel.mDataByteSize)) }
            }
            let before = written
            append(silence)
            if written == before { return }
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let file, (try? file.write(from: buffer)) != nil else { return }
        written += AVAudioFramePosition(buffer.frameLength)
        measure(buffer)
    }

    private func close() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let perSlice = max(Int(buffer.format.sampleRate * Self.slice), 1)
        let stride = buffer.stride
        for i in 0..<Int(buffer.frameLength) {
            sum += samples[i * stride] * samples[i * stride]
            count += 1
            if count == perSlice {
                levels.append(sum / Float(count))
                (sum, count) = (0, 0)
            }
        }
    }

    /// Loudness (RMS) between two moments, in seconds from the start of marking.
    func level(from: Double, to: Double) -> Float {
        lock.lock(); defer { lock.unlock() }
        let first = max(Int(from / Self.slice), 0)
        let last = min(Int(to / Self.slice), levels.count)
        guard first < last else { return 0 }
        return (levels[first..<last].reduce(0, +) / Float(last - first)).squareRoot()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        close()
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
