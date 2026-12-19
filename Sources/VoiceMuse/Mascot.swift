import AppKit

/// The chibi on the result card. Its poses are PNGs the user keeps on this Mac,
/// in `characters/<id>-q/`: 1 rests, 2 laughs now and then, 3 cheers. None ships with the code.
final class Mascot: NSView {
    /// How far the figure reaches below the view, so a hop never shows where it was cut.
    private static let tuck: CGFloat = 12

    private let figure = CALayer()
    private let poses: [NSImage]
    private let charm: Charm
    private let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var turn = 0

    /// The poses for this scene, else Claude's; none for an app without a character.
    static func poses(for stage: Stage?) -> [NSImage] {
        guard let stage else { return [] }
        let own = load(stage)
        return own.isEmpty ? load(.claude) : own
    }

    private static func load(_ stage: Stage) -> [NSImage] {
        let folder = Config.charactersDirectory.appendingPathComponent("\(stage.rawValue)-q", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap(NSImage.init(contentsOf:))
    }

    /// `headroom` is the space above her for hops and hearts.
    init(poses: [NSImage], charm: Charm, width: CGFloat, headroom: CGFloat = 30) {
        self.poses = poses
        self.charm = charm
        let height = width * 0.75
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: height - Mascot.tuck + headroom))
        wantsLayer = true
        layer?.masksToBounds = true
        // Her lower edge melts into the card instead of ending in a straight cut.
        let fade = CAGradientLayer()
        fade.frame = bounds
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor]
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        fade.locations = [0, NSNumber(value: Double(24 / bounds.height))]
        layer?.mask = fade
        figure.anchorPoint = CGPoint(x: 0.5, y: 0)
        figure.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        figure.position = CGPoint(x: width / 2, y: -Mascot.tuck)
        figure.contentsGravity = .resizeAspect
        figure.contentsScale = 3
        layer?.addSublayer(figure)
        pose(0)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { cheer() }

    /// Rises from behind the card, cheers, then breathes and sways.
    func appear() {
        guard !still else { return }
        let rise = CASpringAnimation(keyPath: "transform.translation.y")
        rise.fromValue = -figure.bounds.height
        rise.toValue = 0
        rise.damping = 11
        rise.stiffness = 170
        rise.duration = rise.settlingDuration
        figure.add(rise, forKey: "rise")
        loop("transform.rotation.z", from: -0.028, to: 0.028, over: 1.9)
        loop("transform.scale.y", from: 1, to: 1.025, over: 1.1)
        after(0.6) { $0.cheer() }
        after(5) { $0.idle() }
    }

    /// A hop, with whatever is hers flying about.
    func cheer() {
        pose(2)
        after(1.3) { $0.pose(0) }
        guard !still else { return }
        hop([0, 11, 0, 7, 0])
        if let layer { charm.launch(into: layer, area: bounds.size) }
    }

    /// Laughs every few seconds while the card is up.
    private func idle() {
        turn += 1
        pose(1)
        hop([0, 6, 0])
        after(1.4) { $0.pose(0) }
        after(turn < 3 ? 6 : 14) { $0.idle() }
    }

    private func after(_ seconds: Double, _ act: @escaping (Mascot) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.window?.isVisible == true else { return }
            act(self)
        }
    }

    private func pose(_ index: Int) {
        guard !poses.isEmpty else { return }
        let image = poses[index < poses.count ? index : 0]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        CATransaction.commit()
    }

    private func loop(_ key: String, from: CGFloat, to: CGFloat, over duration: Double) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        figure.add(animation, forKey: key)
    }

    private func hop(_ heights: [CGFloat]) {
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.y")
        animation.values = heights
        animation.duration = Double(heights.count) * 0.13
        figure.add(animation, forKey: "hop")
    }
}
