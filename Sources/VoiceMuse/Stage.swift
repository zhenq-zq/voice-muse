import AppKit
import WebKit

/// The character scene behind the panel: an animated backdrop for each app, with art the
/// user keeps on this Mac. Without the art the panel stays plain, so none ships with the code.
enum Stage: String, CaseIterable {
    case orca, claude, gpt, gemini, deepseek, kimi, doubao, qwen

    /// The app group in `ChatApps` that this scene belongs to.
    var app: String {
        switch self {
        case .orca: "Orca"
        case .claude: "Claude"
        case .gpt: "ChatGPT"
        case .gemini: "Gemini"
        case .deepseek: "DeepSeek"
        case .kimi: "Kimi"
        case .doubao: "豆包"
        case .qwen: "千问"
        }
    }

    init?(app: String) {
        guard let match = Stage.allCases.first(where: { $0.app == app }) else { return nil }
        self = match
    }

    var art: URL { Config.charactersDirectory.appendingPathComponent("\(rawValue).png") }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: art.path) }

    /// Bottom of the backdrop, glass cards, their rim, a switch that is on, text on the button.
    var colors: (base: Int, glass: Int, rim: Int, accent: Int, ink: Int) {
        switch self {
        case .orca: (0x03101F, 0x041426, 0x9FD4FF, 0x4EA8FF, 0x0B2A55)
        case .claude: (0x0B0F24, 0x0A0F25, 0x9FC0FF, 0xF3C98B, 0x16204A)
        case .gpt: (0x04110F, 0x041613, 0x8FE3C8, 0x4FD1AC, 0x0C3B30)
        case .gemini: (0x0E0A26, 0x140C30, 0xD3B4FF, 0xA98BFF, 0x2C1763)
        case .deepseek: (0x04122B, 0x041732, 0x8FD6FF, 0x4FB8EF, 0x06325C)
        case .kimi: (0x0B0F24, 0x0D122C, 0xC9D4FF, 0x93A6EE, 0x16204A)
        case .doubao: (0x1C070C, 0x24090F, 0xFFC4C4, 0xEE7A80, 0x5A1420)
        case .qwen: (0x0D0C2C, 0x0F0E32, 0xB9C0FF, 0x8F93FF, 0x16204A)
        }
    }

    /// A web view that only draws; clicks go to the panel above it.
    func makeView(size: CGSize) -> WKWebView? {
        guard let data = try? Data(contentsOf: art) else { return nil }
        let view = Backdrop(frame: CGRect(origin: .zero, size: size))
        view.setValue(false, forKey: "drawsBackground")
        let html = Stage.page
            .replacingOccurrences(of: "__THEME__", with: rawValue)
            .replacingOccurrences(of: "__ART__", with: "data:image/png;base64," + data.base64EncodedString())
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    private final class Backdrop: WKWebView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// Positions are for a 290 point wide sheet, scaled up to the panel's 320.
    private static let page = #"""
    <!doctype html><html><head><meta charset="utf-8"><style>
    *{margin:0;padding:0;box-sizing:border-box}
    html,body{width:100%;height:100%;overflow:hidden}
    #s{position:relative;width:290px;height:100vh;zoom:1.1034}
    #s>*{position:absolute}
    .orca{background:radial-gradient(circle at 66% 20%,#2f6fb0 0,#0000 46%),linear-gradient(#071b33,#0c3157 40%,#03101f)}
    .claude{background:radial-gradient(circle at 68% 20%,#5a74c0 0,#0000 42%),linear-gradient(#0d1330,#1a2352 40%,#0b0f24)}
    .gpt{background:radial-gradient(circle at 68% 20%,#2f8f7a 0,#0000 44%),linear-gradient(#06211f,#0f3a36 40%,#04110f)}
    .gemini{background:radial-gradient(circle at 68% 20%,#8a62d8 0,#0000 44%),radial-gradient(circle at 8% 52%,#3a6fd866 0,#0000 40%),linear-gradient(#170f3a,#2d1b5e 40%,#0e0a26)}
    .deepseek{background:radial-gradient(circle at 66% 16%,#3fa6d8 0,#0000 46%),linear-gradient(#0a3f6e,#0b2f5c 38%,#04122b)}
    .kimi{background:radial-gradient(circle at 68% 20%,#6b7fc4 0,#0000 44%),linear-gradient(#141b3d,#232c5c 40%,#0b0f24)}
    .doubao{background:radial-gradient(circle at 68% 20%,#c2606a 0,#0000 44%),linear-gradient(#3a1018,#5a1c27 40%,#1c070c)}
    .qwen{background:radial-gradient(circle at 68% 20%,#6a66d0 0,#0000 44%),linear-gradient(#171650,#2a2878 40%,#0d0c2c)}
    #who{width:285px;right:-48px;top:4px;z-index:1}
    .orca #who{filter:drop-shadow(0 0 8px #a8dcff99);right:-58px;top:-30px;-webkit-mask-image:linear-gradient(90deg,#0000,#000 22%)}
    .sonar{left:74px;top:14px;width:150px;height:150px;border-radius:50%;border:1.5px solid #bfe3ff;opacity:0;animation:sonar 4.8s ease-out infinite}
    @keyframes sonar{0%{scale:.2;opacity:.9}100%{scale:2.5;opacity:0}}
    .claude #who{filter:drop-shadow(0 0 7px #ffb46e88)}
    .gpt #who{filter:drop-shadow(0 0 8px #9ff0d688)}
    .gemini #who{filter:drop-shadow(0 0 8px #e3c6ff99)}
    .deepseek #who{filter:drop-shadow(0 0 8px #9fe4ff99);right:-54px}
    .kimi #who{filter:drop-shadow(0 0 8px #d5ddff88)}
    .doubao #who{filter:drop-shadow(0 0 8px #ffd0c488);width:290px;right:-50px;top:8px}
    .qwen #who{filter:drop-shadow(0 0 8px #c9ccff99);right:-42px}
    .back{z-index:0}.front{z-index:2}
    .lamp{left:80px;top:-10px;width:230px;height:230px;border-radius:50%;background:radial-gradient(#ffb96a99,#ff9a4a22 45%,#0000 70%);animation:breathe 4s ease-in-out infinite}
    @keyframes breathe{50%{opacity:.65;transform:scale(1.08)}}
    .page{width:22px;height:28px;border-radius:2px;background:repeating-linear-gradient(#fff3dc 0 5px,#c9a87a 5px 6px);opacity:0;animation:page 7s ease-in-out infinite}
    @keyframes page{0%{translate:0 26px;rotate:-25deg;opacity:0}25%{opacity:.8}100%{translate:18px -52px;rotate:40deg;opacity:0}}
    .petal{width:5px;height:11px;border-radius:50%;background:#ffab57;opacity:0;animation:fall 6s linear infinite}
    @keyframes fall{0%{translate:0 -20px;rotate:0deg;opacity:0}20%,80%{opacity:.95}100%{translate:-34px 120px;rotate:260deg;opacity:0}}
    .aurora{left:-60px;width:410px;height:90px;border-radius:50%;filter:blur(16px);animation:aurora 7s ease-in-out infinite}
    .a0{top:20px;background:linear-gradient(90deg,#0000,#4dffc3cc,#3aa0ff77,#0000)}
    .a1{top:88px;height:60px;background:linear-gradient(90deg,#0000,#9affd8aa,#0000);animation-delay:-2.3s}
    .a2{top:-24px;background:linear-gradient(90deg,#8b6bff77,#0000 40%,#4dffc399,#0000);animation-delay:-4.6s}
    @keyframes aurora{50%{translate:36px 14px;rotate:7deg;scale:1 1.35}}
    .snow{width:2px;height:2px;border-radius:50%;background:#fff;opacity:0;animation:fall 6s linear infinite}
    .tw{animation:tw 3s ease-in-out infinite}@keyframes tw{50%{opacity:.25}}
    .meteor{width:80px;height:1.5px;rotate:-38deg;background:linear-gradient(90deg,#fff,#d3b4ff88,#0000);opacity:0;animation:meteor 3.3s ease-in infinite}
    @keyframes meteor{0%{translate:60px -44px;opacity:0}20%{opacity:1}55%,100%{translate:-110px 86px;opacity:0}}
    .spark{animation:spark 2.4s ease-in-out infinite}@keyframes spark{50%{transform:scale(.45);opacity:.5}}
    .ray{top:-40px;width:30px;height:330px;transform-origin:50% 0;rotate:16deg;background:linear-gradient(#d6f4ff66,#0000);filter:blur(6px);animation:ray 5s ease-in-out infinite}
    @keyframes ray{50%{rotate:7deg;opacity:.45}}
    .whale{left:0;top:64px;opacity:.4;animation:swim 9s linear infinite}
    @keyframes swim{0%{translate:-160px 16px}50%{translate:70px -6px}100%{translate:300px 14px}}
    .bubble{border-radius:50%;border:1px solid #d9f4ffaa;background:radial-gradient(circle at 32% 30%,#fff9,#fff0 45%);opacity:0;animation:rise 5s ease-in-out infinite}
    @keyframes rise{0%{transform:translateY(10px);opacity:0}40%{opacity:.95}100%{transform:translateY(-26px);opacity:0}}
    .moon{left:104px;top:6px;width:178px;height:178px;border-radius:50%;box-shadow:inset -34px 10px 0 0 #fff6d8;filter:drop-shadow(0 0 16px #ffeeb0aa);animation:moon 6s ease-in-out infinite}
    @keyframes moon{50%{filter:drop-shadow(0 0 30px #ffeeb0ee)}}
    .prism{left:-30px;top:196px;width:250px;height:13px;rotate:-13deg;opacity:.55;filter:blur(3px);background:linear-gradient(#ff6b6b,#ffd166,#7ee787,#5ab0ff,#b48cff);-webkit-mask-image:linear-gradient(90deg,#0000,#000)}
    .note{color:#eef1ff;font-family:-apple-system;opacity:0;animation:float 6s ease-in-out infinite;text-shadow:0 0 6px #b8c4ff}
    @keyframes float{0%{translate:0 20px;opacity:0;rotate:-10deg}30%,70%{opacity:1}100%{translate:14px -46px;opacity:0;rotate:14deg}}
    .bokeh{border-radius:50%;background:radial-gradient(#ffd9a0cc,#ff8a6a55 55%,#0000 72%);animation:breathe 5s ease-in-out infinite}
    .sun{left:150px;top:22px;width:92px;height:92px;border-radius:50%;background:radial-gradient(#fff6e6,#ffd6c299 55%,#0000 72%);animation:breathe 6s ease-in-out infinite}
    .mist{left:-90px;width:470px;height:26px;border-radius:50%;background:#e6e8ff55;filter:blur(10px);animation:mist 9s ease-in-out infinite}
    @keyframes mist{50%{translate:60px 0;opacity:.4}}
    .blossom{width:8px;height:8px;border-radius:70% 10% 70% 10%;background:#ffd3e2;opacity:0;animation:fall 6s linear infinite}
    </style></head><body class="__THEME__"><div id="s"></div><script>
    const theme = "__THEME__", sheet = document.getElementById("s"), R = Math.random;
    function add(cls, style, tag) {
      const e = document.createElement(tag || "b");
      e.className = cls; e.style.cssText = style || ""; sheet.appendChild(e); return e;
    }
    function many(n, cls, style) { for (let i = 0; i < n; i++) add(cls, style(i)); }
    const at = (x, y, delay) => `left:${x}px;top:${y}px;animation-delay:-${(R() * delay).toFixed(1)}s;`;
    const size = d => `width:${d}px;height:${d}px;`;
    const pick = list => list[Math.floor(R() * list.length)];
    function svg(cls, body, w, h, style) {
      sheet.insertAdjacentHTML("beforeend", `<svg class="${cls}" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="${style || "left:0;top:0"}">${body}</svg>`);
    }
    function constellation(points, color) {
      const path = "M" + points.map(p => p.join(" ")).join(" L");
      return `<path d="${path}" fill="none" stroke="${color}" stroke-width=".8" opacity=".7"/>` + points.map(p =>
        `<circle class="tw" style="animation-delay:-${(R() * 3).toFixed(1)}s" cx="${p[0]}" cy="${p[1]}" r="2.6" fill="#fff"/>`).join("");
    }
    const who = () => { add("", "", "img").id = "who"; document.getElementById("who").src = "__ART__"; };
    const scenes = {
      orca() {
        many(3, "ray back", i => `left:${40 + i * 84}px;animation-delay:-${i * 1.6}s`);
        many(4, "sonar back", i => `animation-delay:-${i * 1.2}s`);
        who();
        many(18, "bubble front", () => at(8 + R() * 262, 40 + R() * 290, 5) + size(pick([4, 6, 9, 13])));
      },
      claude() {
        add("lamp back");
        many(9, "page back", () => at(10 + R() * 250, 20 + R() * 220, 7) + `transform:scale(${(.6 + R() * .7).toFixed(2)});`);
        who();
        many(14, "petal front", () => at(R() * 280, -10 + R() * 200, 6));
      },
      gpt() {
        many(3, "", () => "");
        [...sheet.children].forEach((e, i) => e.className = `aurora a${i} back`);
        svg("back", '<path d="M0 330V250l46-44 30 30 52-70 44 58 34-30 40 46 44-34v124z" fill="#04201c" opacity=".75"/>', 290, 330);
        who();
        many(22, "snow front", () => at(R() * 286, R() * 300, 6));
      },
      gemini() {
        svg("back", constellation([[24,170],[46,128],[38,84],[66,48],[98,62]], "#d9bfff")
          + constellation([[268,200],[246,160],[262,112],[236,70],[258,34]], "#9fd0ff"), 290, 330);
        many(3, "meteor back", i => `left:${150 + i * 55}px;top:${-10 + i * 22}px;animation-delay:-${i * 1.1}s`);
        who();
        [[150,30,13],[262,66,9],[38,118,8],[250,190,11],[122,96,7],[30,44,6]].forEach(([x, y, r], i) =>
          svg("spark front", '<path transform="translate(10 10)" d="M0-10Q1.5-1.5 10 0 1.5 1.5 0 10-1.5 1.5-10 0-1.5-1.5 0-10z" fill="#f0e2ff"/>',
              20, 20, `left:${x}px;top:${y}px;width:${r * 2}px;height:${r * 2}px;animation-delay:-${i * .6}s`));
      },
      deepseek() {
        many(4, "ray back", i => `left:${20 + i * 72}px;animation-delay:-${i * 1.3}s`);
        svg("whale back", '<path d="M2 26c8-18 40-26 66-18 16 5 24 14 36 14 5-10 12-16 22-16-4 6-5 10-4 14 5 2 11 5 14 11-8-1-14 0-19 3-6-3-11-6-17-6-12 14-34 22-58 18C20 42 6 36 2 26z" fill="#bfe9ff"/>', 146, 50, " ");
        who();
        many(16, "bubble front", () => at(8 + R() * 262, 40 + R() * 290, 5) + size(pick([6, 8, 11, 15])));
      },
      kimi() {
        add("moon back"); add("prism back");
        let lines = "";
        for (let i = 0; i < 5; i++) lines += `<path d="M-20 ${150 + i * 9}C60 ${110 + i * 9} 150 ${200 + i * 9} 310 ${132 + i * 9}" fill="none" stroke="#dfe6ff" stroke-width=".7" opacity=".55"/>`;
        svg("back", lines, 290, 330);
        who();
        many(9, "note front", () => at(8 + R() * 260, 60 + R() * 220, 6) + `font-size:${12 + R() * 12}px;`);
        document.querySelectorAll(".note").forEach(e => e.textContent = pick(["♪", "♫", "♬", "♩"]));
      },
      doubao() {
        many(12, "bokeh back", () => at(R() * 260, R() * 280, 5) + size(16 + R() * 40));
        who();
        many(30, "snow front", () => at(R() * 286, R() * 320, 6) + size(pick([2, 3, 4])));
      },
      qwen() {
        add("sun back");
        svg("back", '<path d="M0 330V190c30-6 40-60 66-58s26 46 54 44 30-30 50-22 30 46 62 30 34-40 58-30v176z" fill="#8f94e8" opacity=".28"/><path d="M0 330V240c36-4 44-52 70-48s34 56 72 46 40-44 66-38 44 34 82 6v124z" fill="#0d0c2c" opacity=".55"/>', 290, 330);
        many(3, "mist back", i => `top:${150 + i * 46}px;animation-delay:-${i * 3}s`);
        who();
        many(16, "blossom front", () => at(R() * 270, -10 + R() * 230, 6));
      },
    };
    scenes[theme]();
    </script></body></html>
    """#
}
