import AppKit
import SwiftUI
import WebKit

/// Everything the drop-down panel shows. Refreshed each time it opens.
final class PanelModel: ObservableObject {
    struct Result {
        var image: NSImage
        var png: Data
        var text: String
        var time: String
    }

    @Published var result: Result?
    @Published var autoPaste = true
    @Published var appCount = 0
    @Published var cardSeconds = 0
    @Published var opensAtLogin = false
    @Published var triggerName = ""
    @Published var retentionDays = 30
    @Published var missingPermissions = 0
    /// The character scene to show; nil keeps the plain sheet.
    @Published var stage: Stage?
    /// Picked by hand rather than following the app in use.
    @Published var pinned = false

    var start: () -> Void = {}
    var copyImage: () -> Void = {}
    var copyText: () -> Void = {}
    var toggleAutoPaste: () -> Void = {}
    var chooseApps: () -> Void = {}
    var chooseCardTime: () -> Void = {}
    var chooseCardSeconds: (Int) -> Void = { _ in }
    var toggleLogin: () -> Void = {}
    var chooseTrigger: () -> Void = {}
    var chooseRetention: () -> Void = {}
    var showPermissions: () -> Void = {}
    var openFolder: () -> Void = {}
    var quit: () -> Void = {}
}

private let ink = Color.white
private let dim = Color.white.opacity(0.55)
private let dark = Color(red: 0.11, green: 0.11, blue: 0.118)
private let cardFill = Color.white.opacity(0.08)

private func hex(_ value: Int) -> Color {
    Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
}

/// Translucent black with white type, one column. With a scene behind it the header grows
/// to leave the character room and the cards become tinted glass.
struct PanelView: View {
    @ObservedObject var model: PanelModel
    var icon: NSImage

    private var stage: Stage? { model.stage }
    private var rowHeight: CGFloat { stage == nil ? 35 : 32 }

    var body: some View {
        VStack(spacing: stage == nil ? 8 : 7) {
            if let stage { plate(stage) } else { header }
            startButton
            card { if stage == nil { resultRow } else { compactResult } }
            card {
                row("自动粘贴到对话框") { toggle(model.autoPaste, model.toggleAutoPaste) }
                line
                link("自动粘贴应用", "\(model.appCount) 个 ›", model.chooseApps)
                line
                if stage == nil {
                    row("结果卡片显示时长") { segments }
                } else {
                    link("结果卡片显示时长", model.cardSeconds == 0 ? "常驻 ›" : "\(model.cardSeconds) 秒 ›",
                         model.chooseCardTime)
                }
            }
            card {
                row("登录时启动") { toggle(model.opensAtLogin, model.toggleLogin) }
                line
                link("标记快捷键", "\(model.triggerName) ›", model.chooseTrigger)
                line
                link("记录保留期限", model.retentionDays == 0 ? "永久 ›" : "\(model.retentionDays) 天 ›",
                     model.chooseRetention)
                line
                link("系统权限", model.missingPermissions == 0 ? "已全部授权 ›" : "缺 \(model.missingPermissions) 项 ›",
                     model.showPermissions, color: model.missingPermissions == 0 ? dim : ink)
            }
            HStack {
                footer("打开记录文件夹", model.openFolder)
                Spacer()
                footer("退出", model.quit)
            }
            .padding(.horizontal, 6).padding(.top, 2)
        }
        .font(.system(size: 13))
        .foregroundColor(ink)
        .padding(12)
        .frame(width: 320)
        .background(stage == nil ? dark.opacity(0.35) : Color.clear)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.15)))
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
    }

    private func plate(_ stage: Stage) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Voice Muse").font(.system(size: 11, weight: .semibold)).tracking(3).opacity(0.85)
            Spacer(minLength: 0)
            Text(stage.app).font(.custom("Iowan Old Style", size: 33).weight(.semibold))
            Text(model.pinned ? "◆ 已选角色" : "◆ 最近使用").font(.system(size: 11.5)).opacity(0.85)
        }
        .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 158)
        .padding(.horizontal, 2)
    }

    private var startButton: some View {
        Button(action: model.start) {
            HStack(spacing: 8) {
                if stage != nil { diamond }
                Text("开始标记").fontWeight(.semibold)
                Text(model.triggerName).opacity(0.55)
                if stage != nil { diamond }
            }
            .foregroundColor(stage.map { hex($0.colors.ink) } ?? dark)
            .frame(maxWidth: .infinity).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: stage == nil ? 11 : 18, style: .continuous)
                .fill(Color.white.opacity(0.92)))
            .shadow(color: stage.map { hex($0.colors.rim).opacity(0.45) } ?? .clear, radius: 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var diamond: some View {
        Rectangle().frame(width: 5, height: 5).rotationEffect(.degrees(45)).opacity(0.45)
    }

    private var header: some View {
        HStack(spacing: 10) {
            // A faint ring keeps the black icon apart from the dark sheet.
            Image(nsImage: icon).resizable().frame(width: 34, height: 34)
                .overlay(RoundedRectangle(cornerRadius: 6.2, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28)).padding(3.3))
            Text("Voice Muse").font(.system(size: 14, weight: .bold))
            Spacer()
            Text("支持任意语音输入法").font(.system(size: 11)).foregroundColor(dim)
        }
        .padding(.horizontal, 2).padding(.bottom, 2)
    }

    @ViewBuilder private var resultRow: some View {
        if let result = model.result {
            HStack(spacing: 10) {
                Image(nsImage: result.image).resizable().scaledToFill()
                    .frame(width: 84, height: 55)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text("最近一次 · \(result.time)").font(.system(size: 12)).foregroundColor(dim)
                    HStack(spacing: 6) {
                        chip("复制图片", model.copyImage)
                        chip("复制文本", model.copyText)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
        } else {
            Text("还没有结果").foregroundColor(dim).frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }

    @ViewBuilder private var compactResult: some View {
        if let result = model.result {
            HStack(spacing: 6) {
                Text("最近一次 · \(result.time)").font(.system(size: 12))
                Spacer()
                chip("复制图片", model.copyImage)
                chip("复制文本", model.copyText)
            }
            .frame(height: 35)
        } else {
            Text("还没有结果").foregroundColor(dim).frame(maxWidth: .infinity).frame(height: 35)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(stage.map { hex($0.colors.glass).opacity(0.62) } ?? cardFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(stage.map { hex($0.colors.rim).opacity(0.27) } ?? .clear))
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }

    private func row<Content: View>(_ title: String, @ViewBuilder _ trailing: () -> Content) -> some View {
        HStack {
            Text(title)
            Spacer()
            trailing()
        }
        .frame(height: rowHeight)
    }

    private func link(_ title: String, _ value: String, _ action: @escaping () -> Void,
                      color: Color = dim) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundColor(color)
            }
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Drawn here: the system switch looks switched off in a window that is not active.
    private func toggle(_ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Capsule().fill(on ? stage.map { hex($0.colors.accent) } ?? ink : Color.white.opacity(0.2))
                .frame(width: 34, height: 20)
                .overlay(Circle().fill(on && stage == nil ? dark : ink).padding(2),
                         alignment: on ? .trailing : .leading)
        }
        .buttonStyle(.plain)
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach([0, 10, 15], id: \.self) { seconds in
                Button { model.chooseCardSeconds(seconds) } label: {
                    Text(seconds == 0 ? "常驻" : "\(seconds) 秒")
                        .font(.system(size: 12))
                        .padding(.horizontal, 8).frame(height: 19)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(model.cardSeconds == seconds ? Color.white.opacity(0.28) : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.12)))
        .fixedSize() // the long row title must not squeeze the choices
    }

    private func chip(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12))
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func footer(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12)).foregroundColor(dim)
        }
        .buttonStyle(.plain)
    }
}

/// Takes the first click and Escape without activating the app.
private final class DropPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

private final class FirstClickHost: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the panel under the menu bar icon and closes it on a click elsewhere.
final class PanelController {
    let model = PanelModel()
    private var panel: DropPanel?
    private var outsideClicks: Any?
    private var cached: (stage: Stage, view: WKWebView)?

    var isOpen: Bool { panel != nil }

    func open(below button: NSStatusBarButton) {
        close()
        guard let window = button.window, let screen = window.screen else { return }
        let host = FirstClickHost(rootView: PanelView(model: model, icon: NSApp.applicationIconImage))
        let size = host.fittingSize
        // Under the sheet: the pull, and room to overshoot.
        let pull: CGFloat = 19, slack: CGFloat = 10
        let frame = CGSize(width: size.width, height: size.height + pull + slack)
        let anchor = window.frame
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
        let origin = CGPoint(x: x, y: anchor.minY - 4 - frame.height)

        let p = DropPanel(contentRect: CGRect(origin: origin, size: frame),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.appearance = NSAppearance(named: .darkAqua)
        p.onCancel = { [weak self] in self?.close() }

        let back = backdrop(size: size)
        back.setFrameOrigin(CGPoint(x: 0, y: pull))
        host.frame = back.bounds
        back.addSubview(host)
        let tab = Self.pullTab(fill: model.stage.map { Self.color($0.colors.base) } ?? NSColor(white: 0.2, alpha: 0.9))
        tab.setFrameOrigin(CGPoint(x: (size.width - tab.frame.width) / 2, y: 0))
        let sheet = NSView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height + pull))
        sheet.wantsLayer = true
        sheet.addSubview(tab)
        sheet.addSubview(back)
        sheet.setFrameOrigin(CGPoint(x: 0, y: frame.height))

        // The window stays put and clips; the sheet is pulled down into it from above.
        let content = NSView(frame: CGRect(origin: .zero, size: frame))
        content.wantsLayer = true
        content.layer?.masksToBounds = true
        content.addSubview(sheet)
        p.contentView = content

        p.makeKeyAndOrderFront(nil)
        // A roller blind: down past the end, back up a little, then still.
        let path = CGMutablePath()
        path.move(to: sheet.frame.origin)
        for y in [slack - 9, slack + 5, slack] { path.addLine(to: CGPoint(x: 0, y: y)) }
        let drop = CAKeyframeAnimation()
        drop.path = path
        drop.keyTimes = [0, 0.68, 0.84, 1]
        drop.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        sheet.animations = ["frameOrigin": drop]
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.7
            sheet.animator().setFrameOrigin(CGPoint(x: 0, y: slack))
        }
        panel = p
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.close()
        }
    }

    /// The character scene if one is chosen, else the blurred sheet.
    private func backdrop(size: CGSize) -> NSView {
        let view: NSView
        if let stage = model.stage, let web = scene(stage, size: size) {
            view = NSView(frame: CGRect(origin: .zero, size: size))
            view.wantsLayer = true
            view.layer?.backgroundColor = Self.color(stage.colors.base).cgColor
            web.frame = view.bounds
            view.addSubview(web)
        } else {
            let glass = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
            glass.material = .hudWindow
            glass.state = .active
            glass.wantsLayer = true
            view = glass
        }
        view.layer?.cornerRadius = 18
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    /// Kept between openings, so the art is only read once.
    private func scene(_ stage: Stage, size: CGSize) -> WKWebView? {
        if let cached, cached.stage == stage, cached.view.frame.size == size { return cached.view }
        guard let view = stage.makeView(size: size) else { return nil }
        cached = (stage, view)
        return view
    }

    private static func color(_ value: Int) -> NSColor {
        NSColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// The pull under the sheet: a small waveform that keeps moving.
    private static func pullTab(fill: NSColor) -> NSView {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 64, height: 19))
        view.wantsLayer = true
        // Flat where it meets the sheet, rounded below.
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: 0, y: 19))
        outline.addArc(tangent1End: .zero, tangent2End: CGPoint(x: 64, y: 0), radius: 13)
        outline.addArc(tangent1End: CGPoint(x: 64, y: 0), tangent2End: CGPoint(x: 64, y: 19), radius: 13)
        outline.addLine(to: CGPoint(x: 64, y: 19))
        outline.closeSubpath()
        let body = CAShapeLayer()
        body.path = outline
        body.fillColor = fill.cgColor
        view.layer?.addSublayer(body)
        for (i, height) in [CGFloat(5), 9, 14, 11, 13, 6].enumerated() {
            let bar = CALayer()
            bar.backgroundColor = CGColor(gray: 1, alpha: 1)
            bar.cornerRadius = 1.5
            bar.frame = CGRect(x: 15.5 + CGFloat(i) * 6, y: (19 - height) / 2, width: 3, height: height)
            let wave = CABasicAnimation(keyPath: "transform.scale.y")
            wave.fromValue = 1
            wave.toValue = 0.35
            wave.duration = 0.55
            wave.autoreverses = true
            wave.repeatCount = .infinity
            wave.timeOffset = Double(i) * 0.18
            bar.add(wave, forKey: "wave")
            view.layer?.addSublayer(bar)
        }
        return view
    }

    func close() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
