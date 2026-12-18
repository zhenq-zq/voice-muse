import AppKit
import SwiftUI
import VoiceMuseCore

let arguments = Array(CommandLine.arguments.dropFirst())

// Permission-free end-to-end check:
//   VoiceMuse --process <screenshot.png> <audio> <out-dir> [kind:x1,y1,x2,y2,start,end ...]
// VOICEMUSE_TYPED simulates text typed by a dictation input method.
if arguments.first == "--process" {
    guard arguments.count >= 4,
          let image = NSImage(contentsOfFile: arguments[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else {
        print("usage: --process <png> <audio> <out-dir> [kind:x1,y1,x2,y2,start,end ...]")
        exit(2)
    }
    var marks: [Mark] = []
    for spec in arguments.dropFirst(4) {
        let parts = spec.split(separator: ":")
        let v = parts.count == 2 ? parts[1].split(separator: ",").compactMap { Double($0) } : []
        guard let kind = MarkKind(rawValue: String(parts.first ?? "")), v.count == 6 else {
            print("bad mark: \(spec)")
            exit(2)
        }
        let from = CGPoint(x: v[0], y: v[1]), to = CGPoint(x: v[2], y: v[3])
        marks.append(Mark(number: marks.count + 1, kind: kind, from: from, to: to, start: v[4], end: v[5],
                          points: kind == .pen ? [from, to] : []))
    }
    let folder = URL(fileURLWithPath: arguments[3], isDirectory: true)
    let audio = URL(fileURLWithPath: arguments[2])
    Task {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let size = CGSize(width: image.width, height: image.height)
            let output = try await Pipeline.run(screenshot: image, pointSize: size, marks: marks,
                                                audio: audio, folder: folder,
                                                typed: ProcessInfo.processInfo.environment["VOICEMUSE_TYPED"] ?? "")
            print(output.text)
            exit(0)
        } catch {
            print("error: \(error.localizedDescription)")
            exit(1)
        }
    }
    dispatchMain()
}

// Draws the drop-down panel to a picture, to check its layout without clicking.
if arguments.first == "--panel", arguments.count == 3 {
    MainActor.assumeIsolated {
        let model = PanelModel()
        model.appCount = 7
        model.triggerName = "右 ⌘"
        if let png = FileManager.default.contents(atPath: arguments[1]), let image = NSImage(data: png) {
            model.result = .init(image: image, png: png, text: "", time: "12:30")
        }
        model.autoPaste = true
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        let renderer = ImageRenderer(content: PanelView(model: model, icon: icon)
            .background(Color(white: 0.4)))
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { exit(1) }
        try! data.write(to: URL(fileURLWithPath: arguments[2]))
    }
    exit(0)
}

let app = NSApplication.shared
// --no-prompts launches without raising any permission dialog (for smoke tests).
let delegate = AppDelegate(promptForPermissions: !arguments.contains("--no-prompts"))
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
