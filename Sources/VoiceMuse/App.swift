import AppKit
import AVFoundation
import Carbon.HIToolbox
import ScreenCaptureKit
import VoiceMuseCore

/// A menu item that runs a closure.
private final class MenuChoice: NSMenuItem {
    private var pick: () -> Void = {}

    convenience init(title: String, pick: @escaping () -> Void) {
        self.init(title: title, action: #selector(run), keyEquivalent: "")
        self.pick = pick
        target = self
    }

    @objc private func run() { pick() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private enum State { case idle, starting, marking, processing }

    private let promptForPermissions: Bool
    private var state = State.idle
    private var reports = PressReports()
    private var pressedWhileStarting = false
    private var statusItem: NSStatusItem!
    private var hotKeys: HotKeys!
    private var tapMonitor: TapMonitor!
    private var keyTap: KeyTap?
    private var trustTimer: Timer?

    private var recorder: Recorder?
    private var overlay: OverlayPanel?
    private var screenshot: CGImage?
    private var windows: [WindowInfo] = []
    private var folder: URL?
    private var originApp: NSRunningApplication?
    private var targetApp: NSRunningApplication?
    private var recentChat: NSRunningApplication?
    /// The listed app used last, which the panel's scene follows.
    private var currentApp: String?
    private var mouseTap: MouseTap?
    private var last: Output?
    private let panel = PanelController()

    init(promptForPermissions: Bool) {
        self.promptForPermissions = promptForPermissions
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setIcon(.idle)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        wirePanel()
        Settings.pruneSessions()

        hotKeys = HotKeys()
        let ok = hotKeys.register(id: 1, keyCode: Config.chordKeyCode, modifiers: Config.chordModifiers) {
            [weak self] in self?.toggle()
        }
        if !ok { Toast.show("快捷键 \(Config.chordName) 已被占用", seconds: 4) }
        tapMonitor = TapMonitor { [weak self] in self?.tapped(by: .monitor) }
        trackChatApps()

        if promptForPermissions {
            requestPermissions()
            Task { try? await Transcriber.installModelIfNeeded() }
        }
    }

    // MARK: Destination

    private func trackChatApps() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.follow(app)
            self?.remember(app)
            ResultCard.wear(self?.scene)
        }
        // Before any app switch: the frontmost chat window, else the one remembered.
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                 kCGNullWindowID) as? [[String: Any]] ?? []
        let visible = windows.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }
            .compactMap(NSRunningApplication.init(processIdentifier:))
        let saved = UserDefaults.standard.string(forKey: "lastChat")
        let first = ([NSWorkspace.shared.frontmostApplication].compactMap { $0 } + visible)
            .first { ChatApps.isFallback($0.bundleIdentifier, allowed: Settings.allowedApps) }
        remember(first ?? NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == saved && saved != nil })
        follow(recentChat)
        follow(NSWorkspace.shared.frontmostApplication)
    }

    private func follow(_ app: NSRunningApplication?) {
        guard let id = app?.bundleIdentifier,
              let name = ChatApps.groups.first(where: { $0.ids.contains(id) })?.name ?? Settings.addedApps[id]
        else { return }
        currentApp = name
    }

    /// The character for the app in front: none where that app has none,
    /// else the one picked by hand or the app's own.
    private var scene: Stage? {
        guard currentApp.flatMap(Stage.init(app:)) != nil else { return nil }
        return (Settings.stageApp ?? currentApp).flatMap(Stage.init(app:))
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let app, ChatApps.isFallback(app.bundleIdentifier, allowed: Settings.allowedApps) else { return }
        recentChat = app
        UserDefaults.standard.set(app.bundleIdentifier, forKey: "lastChat")
    }

    // MARK: Permissions — only ever asks; the user grants them.

    private func requestPermissions() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                self?.tapMonitor.start()
            }
        }
    }

    // MARK: Panel

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        if panel.isOpen { return panel.close() }
        refreshPanel()
        panel.open(below: button)
    }

    /// `preview` shows a character just picked, even from an app that has none.
    private func refreshPanel(preview: Stage? = nil) {
        let model = panel.model
        model.result = lastResult()
        model.autoPaste = Settings.autoPaste
        model.appCount = Settings.allowedAppCount
        model.cardSeconds = Settings.cardSeconds
        model.opensAtLogin = Settings.opensAtLogin
        model.triggerName = Settings.triggerKey.name
        model.retentionDays = Settings.retentionDays
        model.missingPermissions = permissions().filter { !$0.granted }.count
        // The scene is built with the panel, so it only changes between openings.
        if !panel.isOpen {
            let wanted = preview ?? scene
            model.stage = wanted?.isAvailable == true ? wanted : nil
            model.pinned = Settings.stageApp != nil
        }
    }

    /// The result of this run, else the newest one still on disk.
    private func lastResult() -> PanelModel.Result? {
        let manager = FileManager.default
        let folder = last?.folder ?? (try? manager.contentsOfDirectory(atPath: Config.sessionsDirectory.path))?
            .sorted(by: >)
            .map { Config.sessionsDirectory.appendingPathComponent($0) }
            .first { manager.fileExists(atPath: $0.appendingPathComponent("mark.md").path) }
        guard let folder,
              let png = try? Data(contentsOf: folder.appendingPathComponent("mark.png")),
              let text = try? String(contentsOf: folder.appendingPathComponent("mark.md"), encoding: .utf8),
              let image = NSImage(data: png) else { return nil }
        // Folder names are yyyyMMdd-HHmmss-SSS.
        let digits = folder.lastPathComponent.dropFirst(9).prefix(4)
        return .init(image: image, png: png, text: text, time: "\(digits.prefix(2)):\(digits.suffix(2))")
    }

    private func wirePanel() {
        let model = panel.model
        model.start = { [weak self] in
            self?.panel.close()
            // Let the panel go before the screen is captured.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.toggle() }
        }
        model.copyImage = { [weak self] in
            Clipboard.write(png: self?.panel.model.result?.png, text: nil)
            self?.panel.close()
            Toast.show("图片已复制")
        }
        model.copyText = { [weak self] in
            Clipboard.write(png: nil, text: self?.panel.model.result?.text)
            self?.panel.close()
            Toast.show("文本已复制")
        }
        model.toggleAutoPaste = { [weak self] in
            Settings.autoPaste.toggle()
            self?.refreshPanel()
        }
        model.chooseApps = { [weak self] in self?.chooseApps() }
        model.chooseCardTime = { [weak self] in
            self?.popUp([0, 10, 15].map { seconds in
                (seconds == 0 ? "常驻" : "\(seconds) 秒", seconds == Settings.cardSeconds, {
                    Settings.cardSeconds = seconds
                })
            })
        }
        model.chooseCardSeconds = { [weak self] seconds in
            Settings.cardSeconds = seconds
            self?.refreshPanel()
        }
        model.toggleLogin = { [weak self] in
            do { try Settings.setOpensAtLogin(!Settings.opensAtLogin) } catch {
                Toast.show("登录启动设置失败：\(error.localizedDescription)", seconds: 4)
            }
            self?.refreshPanel()
        }
        model.chooseTrigger = { [weak self] in
            self?.popUp(TriggerKey.allCases.map { key in
                (key.name, key == Settings.triggerKey, {
                    Settings.triggerKey = key
                    self?.tapMonitor.stop()
                    self?.tapMonitor = TapMonitor { self?.tapped(by: .monitor) }
                })
            })
        }
        model.chooseRetention = { [weak self] in
            self?.popUp([7, 30, 0].map { days in
                (days == 0 ? "永久" : "\(days) 天（超期记录移至废纸篓）", days == Settings.retentionDays, {
                    Settings.retentionDays = days
                    Settings.pruneSessions()
                })
            })
        }
        model.showPermissions = { [weak self] in
            self?.popUp((self?.permissions() ?? []).map { item in
                ("\(item.name)：\(item.granted ? "已授权" : "未授权…")", false, {
                    self?.panel.close()
                    let base = "x-apple.systempreferences:com.apple.preference.security?"
                    if let url = URL(string: base + item.pane) { NSWorkspace.shared.open(url) }
                })
            })
        }
        model.openFolder = { [weak self] in
            self?.panel.close()
            try? FileManager.default.createDirectory(at: Config.sessionsDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(Config.sessionsDirectory)
        }
        model.quit = { NSApp.terminate(nil) }
    }

    private func permissions() -> [(name: String, granted: Bool, pane: String)] {
        [
            ("屏幕录制", CGPreflightScreenCaptureAccess(), "Privacy_ScreenCapture"),
            ("麦克风", AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, "Privacy_Microphone"),
            ("辅助功能（\(Settings.triggerKey.name) 与自动粘贴）", AXIsProcessTrusted(), "Privacy_Accessibility"),
        ]
    }

    private func popUp(_ choices: [(title: String, checked: Bool, pick: () -> Void)]) {
        let menu = NSMenu()
        for choice in choices {
            let item = MenuChoice(title: choice.title) { [weak self] in
                choice.pick()
                self?.refreshPanel()
            }
            item.state = choice.checked ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Ticking an app shows its scene. Which apps may be pasted into is a submenu.
    private func chooseApps() {
        func item(_ title: String, _ checked: Bool, _ pick: @escaping () -> Void) -> NSMenuItem {
            let item = MenuChoice(title: title, pick: pick)
            item.state = checked ? .on : .off
            return item
        }
        let added = Settings.addedApps.sorted { $0.value < $1.value }
        let menu = NSMenu()
        menu.addItem(item("跟随当前应用", Settings.stageApp == nil) { [weak self] in self?.show(nil) })
        menu.addItem(.separator())
        for name in ChatApps.groups.map(\.name) + added.map(\.value) {
            menu.addItem(item(name, Settings.stageApp == name) { [weak self] in self?.show(name) })
        }
        menu.addItem(.separator())

        let allowed = NSMenu()
        for group in ChatApps.groups {
            allowed.addItem(item(group.name, !Settings.disabledApps.contains(group.name)) { [weak self] in
                Settings.disabledApps.formSymmetricDifference([group.name])
                self?.refreshPanel()
            })
        }
        for (id, name) in added {
            allowed.addItem(item(name, true) { [weak self] in
                Settings.addedApps[id] = nil
                self?.refreshPanel()
            })
        }
        allowed.addItem(item("添加应用…", false) { [weak self] in self?.addApp() })
        let parent = NSMenuItem(title: "允许自动粘贴", action: nil, keyEquivalent: "")
        parent.submenu = allowed
        menu.addItem(parent)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func show(_ name: String?) {
        Settings.stageApp = name
        // Drop it again, so the new scene arrives with the animation.
        panel.close()
        refreshPanel(preview: name.flatMap(Stage.init(app:)))
        if let button = statusItem.button { panel.open(below: button) }
        // The card changes with the pick, to the same character as the panel.
        ResultCard.wear(name.map { Stage(app: $0) } ?? scene)
    }

    private func addApp() {
        panel.close()
        NSApp.activate()
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.message = "选择允许自动粘贴的应用"
        guard open.runModal() == .OK, let url = open.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        Settings.addedApps[id] = url.deletingPathExtension().lastPathComponent
    }

    private func setIcon(_ icon: MenuIcon) {
        statusItem.button?.image = icon.image
    }

    // MARK: Session

    private func tapped(by watcher: PressReports.Watcher) {
        // The second report of a press must not reopen what the first has just cancelled.
        guard reports.isNewPress(from: watcher, at: ProcessInfo.processInfo.systemUptime) else { return }
        Log.write("trigger (\(watcher)) while \(state)")
        toggle()
    }

    private func toggle() {
        switch state {
        case .idle: Task { @MainActor in await self.begin() }
        case .marking: Task { @MainActor in await self.finish() }
        case .starting: pressedWhileStarting = true
        case .processing: break
        }
    }

    @MainActor private func begin() async {
        guard state == .idle else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            Toast.show("屏幕录制权限未授予 · 授权后请重新启动应用", seconds: 4)
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            Toast.show("麦克风权限未授予 · 授权后请重试", seconds: 4)
            return
        }
        state = .starting
        pressedWhileStarting = false
        panel.close()
        ResultCard.close()
        Settings.pruneSessions()
        originApp = NSWorkspace.shared.frontmostApplication
        let targetID = Settings.autoPaste
            ? ChatApps.target(origin: originApp?.bundleIdentifier, recent: recentChat?.bundleIdentifier,
                              allowed: Settings.allowedApps)
            : nil
        targetApp = targetID == nil ? nil : targetID == originApp?.bundleIdentifier ? originApp : recentChat
        if targetApp?.isTerminated == true { targetApp = nil }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            state = .idle
            return
        }
        do {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
            let folder = Config.sessionsDirectory.appendingPathComponent(formatter.string(from: Date()),
                                                                         isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            self.folder = folder
            Log.write("begin \(folder.lastPathComponent) from=\(originApp?.bundleIdentifier ?? "?") input=\(inputSourceID())")

            // Follows the voice software's microphone; before the capture so no word is lost.
            let recorder = Recorder(url: folder.appendingPathComponent("audio.caf"))
            recorder.start()
            self.recorder = recorder

            let image = try await capture(screen)
            // Pressed twice in a row: nothing was wanted.
            if pressedWhileStarting { return cancel() }
            screenshot = image
            windows = ScreenContext.windows(on: screen)
            let panel = OverlayPanel(screen: screen, screenshot: image, recorder: recorder,
                                     canMark: { [weak self, weak recorder] in
                                         self?.state == .marking && recorder?.allowsMarking == true
                                     }) { timestamp in
                max(0, timestamp - recorder.startTime)
            }
            panel.present()
            overlay = panel
            state = .marking
            // Also catches the tap that voice software keeps to itself.
            reports = PressReports()
            keyTap = KeyTap { [weak self] in
                if self?.state == .marking { self?.tapped(by: .keyTap) }
            }
            mouseTap = MouseTap { [weak panel] type, event in
                guard let panel else { return false }
                return Self.route(type, event, to: panel.canvas, on: screen)
            }
            setIcon(.marking)
            hotKeys.register(id: 2, keyCode: UInt32(kVK_Escape), modifiers: 0) { [weak self] in self?.cancel() }
            // F1 box, F2 arrow, F3 pen, only while marking.
            for (i, key) in [kVK_F1, kVK_F2, kVK_F3].enumerated() {
                let kind = ToolPicker.kinds[i].kind
                hotKeys.register(id: UInt32(3 + i), keyCode: UInt32(key), modifiers: 0) { [weak panel] in
                    panel?.tools.select(kind)
                }
            }
        } catch {
            cancel()
            Toast.show("标记启动失败：\(error.localizedDescription)", on: screen, seconds: 4)
        }
    }

    private func inputSourceID() -> String {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "?" }
        return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
    }

    /// Feeds a swallowed click to the canvas. Clicks on other screens pass through.
    private static func route(_ type: CGEventType, _ event: CGEvent,
                              to canvas: OverlayView, on screen: NSScreen) -> Bool {
        // CGEvent locations start at the top left of the primary screen.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let p = CGPoint(x: event.location.x - screen.frame.minX,
                        y: event.location.y - (primaryHeight - screen.frame.maxY))
        let inside = CGRect(origin: .zero, size: screen.frame.size).contains(p)
        let shift = event.flags.contains(.maskShift)
        let time = ProcessInfo.processInfo.systemUptime
        switch type {
        case .leftMouseDown where inside: canvas.press(at: p, timestamp: time)
        case .leftMouseDragged where inside, .mouseMoved where inside && canvas.isBusy:
            // Let through, so the pointer is sure to follow; only the press and release matter to others.
            canvas.drag(to: p, shift: shift, timestamp: time)
            return false
        case .leftMouseUp where inside || canvas.isBusy: canvas.release(at: p, shift: shift, timestamp: time)
        case .rightMouseDown, .rightMouseUp: return inside
        default: return false
        }
        return true
    }

    private func capture(_ screen: NSScreen) async throws -> CGImage {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let id = screen.deviceDescription[key] as? CGDirectDisplayID ?? CGMainDisplayID()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw NSError(domain: "VoiceMuse", code: 3, userInfo: [NSLocalizedDescriptionKey: "找不到当前屏幕"])
        }
        // Our own card and toast stay out of the picture.
        let ours = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    private func closeSession() {
        for id: UInt32 in 2...5 { hotKeys.unregister(id: id) }
        mouseTap?.stop()
        mouseTap = nil
        keyTap?.stop()
        keyTap = nil
        recorder?.stop()
        recorder = nil
        overlay?.orderOut(nil)
        overlay = nil
        screenshot = nil
    }

    private func cancel() {
        closeSession()
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
        state = .idle
        setIcon(.idle)
    }

    @MainActor private func finish() async {
        guard state == .marking, let overlay, let screenshot, let folder else { return }
        state = .processing
        setIcon(.processing)
        let stopRequested = ProcessInfo.processInfo.systemUptime
        // Let the voice software finish typing. Some only type once their key press has
        // ended them, so wait for words if ⌥ was used or anything was recorded.
        let recorded = recorder?.hasAudio == true
        let spoke = keyTap?.sawOption == true || recorded
        let text = overlay.dictation.textView
        var waited = 0.0
        if spoke || !text.string.isEmpty || text.hasMarkedText() {
            overlay.dictation.collecting = true
            while state == .processing, !DictationWait.isOver(
                elapsed: waited, listening: recorder?.isListening == true,
                grown: overlay.dictation.hasNewWords, quiet: overlay.dictation.quiet) {
                try? await Task.sleep(for: .milliseconds(100))
                waited = ProcessInfo.processInfo.systemUptime - stopRequested
            }
        }
        guard state == .processing else { return } // cancelled meanwhile
        Log.write(String(format: "stop: recorded=%d marks=%d typed=%d waited=%.1fs listening=%d",
                         recorded ? 1 : 0, overlay.canvas.allMarks.count, text.string.count, waited,
                         recorder?.isListening == true ? 1 : 0))
        // Nothing said and nothing marked: a tap to close.
        if text.string.isEmpty, !recorded, overlay.canvas.allMarks.isEmpty {
            Log.write("cancelled: no voice")
            let screen = overlay.screen
            cancel()
            Toast.show("未录到语音 · 标记已取消", on: screen)
            return
        }
        let typed = overlay.dictation.textView.string
        let started = recorder?.startTime ?? stopRequested
        let timing: [String: Any] = [
            "waited": waited,
            "voice": recorder?.voiceSpans ?? [],
            "input": inputSourceID(),
            "stopRequested": stopRequested - started,
            "collected": ProcessInfo.processInfo.systemUptime - started,
        ]
        let insertions = overlay.dictation.insertions
        let marks = overlay.canvas.allMarks
        let tapUsed = mouseTap != nil
        let size = overlay.canvas.bounds.size
        let screen = overlay.screen
        let windows = windows
        closeSession()
        defer {
            state = .idle
            setIcon(.idle)
        }
        let audio = folder.appendingPathComponent("audio.caf")
        do {
            let output = try await Pipeline.run(screenshot: screenshot, pointSize: size, marks: marks,
                                                audio: recorded ? audio : nil, folder: folder,
                                                typed: typed, insertions: insertions, windows: windows)
            last = output
            log(output, marks: marks, typed: typed, insertions: insertions, timing: timing,
                tapUsed: tapUsed, in: folder)
            // Keep the recording only when nothing could be made of it.
            if output.heardSpeech { try? FileManager.default.removeItem(at: audio) }
            // Say so when the words are the Mac's own, not the voice software's.
            let fallback = recorded && typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            await deliver(output, screen: screen, note: fallback ? "（未收到语音软件文本，已采用本机识别）" : "")
        } catch {
            Toast.show("处理失败：\(error.localizedDescription)", on: screen, seconds: 5)
        }
    }

    /// Everything the pairing was based on, so a wrong result can be explained.
    private func log(_ output: Output, marks: [Mark], typed: String, insertions: [Align.Insertion],
                     timing: [String: Any], tapUsed: Bool, in folder: URL) {
        let record: [String: Any] = [
            "origin": originApp?.bundleIdentifier ?? "",
            "target": targetApp?.bundleIdentifier ?? "",
            "mouseTap": tapUsed,
            "typed": typed,
            // Shows whether the input method was still typing when the session ended.
            "insertions": insertions.map { [Double($0.length), $0.time] },
            "timing": timing,
            "heard": output.local.map { [$0.text, $0.start, $0.end] as [Any] },
            "silences": output.silences.map { [$0.start, $0.end] },
            "marks": marks.map { [$0.kind.rawValue, $0.start, $0.end] as [Any] },
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: record) else { return }
        try? data.write(to: folder.appendingPathComponent("session.json"))
    }

    // MARK: Delivery

    @MainActor private func deliver(_ output: Output, screen: NSScreen?, note: String) async {
        // Give keyboard focus time to return from the overlay.
        try? await Task.sleep(for: .milliseconds(200))
        var pasted = false
        // Do not pull the user away if they have moved on to something else.
        let current = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if AXIsProcessTrusted(), let target = targetApp,
           current == originApp?.processIdentifier || current == target.processIdentifier,
           await bringForward(target) {
            pasted = await paste(output, into: target)
        } else {
            Clipboard.write(png: output.png, text: output.text)
        }
        if !pasted {
            Log.write("not pasted: trusted=\(AXIsProcessTrusted() ? 1 : 0) "
                + "front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") "
                + "origin=\(originApp?.bundleIdentifier ?? "?") target=\(targetApp?.bundleIdentifier ?? "none")")
        }
        ResultCard.show(output, on: screen, stage: scene, pasted: pasted) { [weak self] in
            Task { @MainActor in
                guard let self, let front = NSWorkspace.shared.frontmostApplication else { return }
                guard AXIsProcessTrusted() else {
                    Clipboard.write(png: output.png, text: output.text)
                    Toast.show("已复制 · 按 ⌘V 粘贴")
                    return
                }
                _ = await self.paste(output, into: front)
            }
        }
        var message = pasted ? "已粘贴至 \(targetApp?.localizedName ?? "对话框")" : "未自动粘贴 · 选中输入框后点击右下角卡片"
        message += output.heardSpeech ? note : "（未识别到语音）"
        Log.write("done: pasted=\(pasted ? 1 : 0) heard=\(output.heardSpeech ? 1 : 0)")
        Toast.show(message, on: screen, seconds: note.isEmpty ? 3 : 5)
    }

    @MainActor private func bringForward(_ app: NSRunningApplication) async -> Bool {
        if isFrontmost(app) { return true }
        guard let url = app.bundleURL else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        for _ in 0..<20 where !isFrontmost(app) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))
        return isFrontmost(app)
    }

    private func isFrontmost(_ app: NSRunningApplication) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    @MainActor private func paste(_ output: Output, into app: NSRunningApplication) async -> Bool {
        var complete = true
        for step in Clipboard.steps(forBundleID: app.bundleIdentifier) {
            // Never paste into a different app than the one intended.
            guard isFrontmost(app) else {
                Log.write("paste stopped before \(step): front="
                    + (NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"))
                complete = false
                break
            }
            Clipboard.write(png: step == .image ? output.png : nil,
                            text: step == .text ? Clipboard.text(output.text, forBundleID: app.bundleIdentifier) : nil)
            pressPaste()
            try? await Task.sleep(for: .milliseconds(700))
        }
        Clipboard.write(png: output.png, text: output.text)
        return complete
    }

    private func pressPaste() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
