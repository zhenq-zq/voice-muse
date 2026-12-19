import AppKit

/// What flies when a character cheers and drifts behind her the rest of the time.
/// Each has her own, so no two cards sparkle alike.
struct Charm {
    enum Flight { case bubble, burst, petal, paw, spout, note, bean, breeze }

    let glyphs: [String]
    let colors: [Int]
    let flight: Flight

    static func of(_ stage: Stage) -> Charm {
        switch stage {
        case .orca: Charm(glyphs: ["○", "○", "◦"], colors: [0xFFFFFF, 0x8FD0FF], flight: .bubble)
        case .claude: Charm(glyphs: ["❋", "❋", "📄"], colors: [0xFF9A4D, 0xFFD9A0], flight: .burst)
        case .gpt: Charm(glyphs: ["❀"], colors: [0xFFFFFF, 0xFFD3E4], flight: .petal)
        case .gemini: Charm(glyphs: ["ฅ", "✦"], colors: [0xFF9AD5, 0xFFD76A], flight: .paw)
        case .deepseek: Charm(glyphs: ["💧"], colors: [0x8FD6FF], flight: .spout)
        case .kimi: Charm(glyphs: ["♪", "♫", "♬"], colors: [0xFFE7A0, 0xFFFFFF], flight: .note)
        case .doubao: Charm(glyphs: ["🫘"], colors: [0xFFC48A], flight: .bean)
        case .qwen: Charm(glyphs: ["✿", "✿", "☁︎"], colors: [0xFFD27A, 0xFFFFFF], flight: .breeze)
        }
    }

    private func piece(_ index: Int, size: CGFloat) -> CATextLayer {
        let hex = colors[index % colors.count]
        let layer = CATextLayer()
        layer.string = glyphs[index % glyphs.count]
        layer.fontSize = size
        layer.foregroundColor = CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                                        blue: CGFloat(hex & 255) / 255, alpha: 1)
        layer.alignmentMode = .center
        layer.contentsScale = 3
        layer.bounds = CGRect(x: 0, y: 0, width: size * 1.6, height: size * 1.4)
        return layer
    }

    /// The pieces of one cheer, inside a view of `area` with its origin at the bottom left.
    func launch(into host: CALayer, area: CGSize) {
        let count = flight == .bubble || flight == .petal ? 9 : 7
        for i in 0..<count { launch(i, of: count, into: host, area: area) }
    }

    private func launch(_ i: Int, of count: Int, into host: CALayer, area: CGSize) {
        let w = area.width, h = area.height, side: CGFloat = i % 2 == 0 ? -1 : 1
        func random(_ low: CGFloat, _ high: CGFloat) -> CGFloat { .random(in: low...high) }
        let path = CGMutablePath()
        var scale: [CGFloat] = [1, 1], turn: [CGFloat] = [0, 0]
        var duration = 1.3, delay = Double(i) * 0.08

        switch flight {
        case .bubble: // rises and wobbles, swelling
            let x = random(w * 0.14, w * 0.86), y = random(h * 0.24, h * 0.5)
            path.move(to: CGPoint(x: x, y: y))
            path.addCurve(to: CGPoint(x: x + random(-6, 6), y: y + 66),
                          control1: CGPoint(x: x + 16 * side, y: y + 22), control2: CGPoint(x: x - 16 * side, y: y + 44))
            scale = [0.5, 1.25]
            duration = 1.6
        case .burst: // out from her head, spinning
            let angle = CGFloat.pi * (0.06 + 0.88 * CGFloat(i) / CGFloat(count - 1))
            path.move(to: CGPoint(x: w / 2, y: h * 0.5))
            path.addLine(to: CGPoint(x: w / 2 + cos(angle) * 72, y: h * 0.5 + sin(angle) * 62))
            scale = [0.4, 1.15]
            turn = [0, side * 3.4]
            duration = 1.1
            delay = Double(i) * 0.03
        case .petal: // drifts down, rocking
            let x = random(w * 0.1, w * 0.9)
            path.move(to: CGPoint(x: x, y: h * 0.96))
            path.addCurve(to: CGPoint(x: x + random(-14, 14), y: h * 0.3),
                          control1: CGPoint(x: x + 22 * side, y: h * 0.74), control2: CGPoint(x: x - 22 * side, y: h * 0.52))
            turn = [-1.2 * side, 1.6 * side]
            duration = 1.8
        case .paw: // pops up here and there, like steps
            let x = w / 2 + side * random(w * 0.2, w * 0.42), y = h * (0.22 + 0.62 * CGFloat(i) / CGFloat(count))
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + 6))
            scale = [0.1, 1.5, 1, 1]
            turn = [side * 0.35, side * 0.35]
            delay = Double(i) * 0.13
        case .spout: // a whale's blow: up from the top, falling to both sides
            let top = CGPoint(x: w / 2, y: h * 0.7), reach = random(30, 74) * side
            path.move(to: top)
            path.addQuadCurve(to: CGPoint(x: top.x + reach, y: h * 0.42),
                              control: CGPoint(x: top.x + reach * 0.35, y: h * 1.22))
            scale = [0.6, 1.1]
            duration = 1.2
            delay = Double(i) * 0.06
        case .note: // floats up along a wave
            let x = w / 2 + side * random(w * 0.2, w * 0.4), y = random(h * 0.25, h * 0.45)
            path.move(to: CGPoint(x: x, y: y))
            path.addCurve(to: CGPoint(x: x + side * 14, y: y + 62),
                          control1: CGPoint(x: x + side * 24, y: y + 16), control2: CGPoint(x: x - side * 18, y: y + 42))
            turn = [-0.35, 0.35]
            duration = 1.5
            delay = Double(i) * 0.14
        case .bean: // hops out from below and drops
            let start = CGPoint(x: w / 2 + side * random(44, 58), y: h * 0.14)   // clear of her face
            let end = CGPoint(x: w / 2 + side * random(68, 82), y: h * 0.12)
            path.move(to: start)
            path.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2, y: h * random(1.1, 1.5)))
            turn = [0, side * 5]
            duration = 1.2
        case .breeze: // swept across by her fan
            let y = random(h * 0.3, h * 0.66)
            path.move(to: CGPoint(x: 10, y: y))
            path.addCurve(to: CGPoint(x: w - 10, y: y + random(8, 30)),
                          control1: CGPoint(x: w * 0.3, y: y + 40), control2: CGPoint(x: w * 0.66, y: y - 26))
            turn = [0, 4]
            duration = 1.4
            delay = Double(i) * 0.1
        }

        let size: CGFloat = switch flight {
        case .bubble: random(13, 22)
        case .bean: random(9, 13)
        default: random(11, 18)
        }
        let layer = piece(i, size: size)
        layer.position = path.currentPoint
        layer.opacity = 0
        host.addSublayer(layer)

        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.14, 0.7, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = scale
        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.values = turn
        let group = CAAnimationGroup()
        group.animations = [move, fade, grow, spin]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        layer.add(group, forKey: "fly")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + duration + 0.1) { layer.removeFromSuperlayer() }
    }

    /// Small ones that stay behind her, moving the way hers fly.
    func drift(into host: CALayer, area: CGRect, still: Bool) {
        let shift: CGSize = switch flight {
        case .bubble, .spout, .note, .bean: CGSize(width: 0, height: 12)
        case .petal: CGSize(width: 5, height: -14)
        case .breeze: CGSize(width: 14, height: 2)
        case .burst, .paw: .zero
        }
        for i in 0..<12 {
            let layer = piece(i, size: .random(in: 7...12))
            layer.position = CGPoint(x: .random(in: area.minX...area.maxX), y: .random(in: area.minY...area.maxY))
            layer.opacity = 0.75
            host.addSublayer(layer)
            guard !still else { continue }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.85
            fade.toValue = 0.12
            let move = CABasicAnimation(keyPath: "position")
            move.byValue = NSValue(size: shift)
            let group = CAAnimationGroup()
            group.animations = [fade, move]
            group.duration = .random(in: 1.4...2.8)
            group.autoreverses = true
            group.repeatCount = .infinity
            layer.add(group, forKey: "drift")
        }
    }
}
