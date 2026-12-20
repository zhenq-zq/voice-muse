import AppKit
import Vision
import VoiceMuseCore

/// Reads where a screenshot's marks landed: the windows on it and the words in it.
enum ScreenContext {
    /// Windows on `screen`, front to back, in the marks' coordinates.
    static func windows(on screen: NSScreen) -> [WindowInfo] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let origin = CGPoint(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard item[kCGWindowLayer as String] as? Int == 0,
                  item[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let id = item[kCGWindowNumber as String] as? UInt32,
                  let pid = item[kCGWindowOwnerPID as String] as? Int32,
                  pid != ProcessInfo.processInfo.processIdentifier,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 80, frame.height > 80 else { return nil }
            return WindowInfo(id: id, pid: pid, app: item[kCGWindowOwnerName as String] as? String ?? "",
                              title: item[kCGWindowName as String] as? String ?? "",
                              frame: frame.offsetBy(dx: -origin.x, dy: -origin.y))
        }
    }

    /// The file or web address a window shows, where its app says so to Accessibility.
    static func document(of window: WindowInfo) -> String? {
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var out: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
        }
        let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        // Only a window known by its title: another one's file would mislead.
        let match = windows.first { value($0, kAXTitleAttribute) as? String == window.title }
            ?? (windows.count == 1 ? windows.first : nil)
        guard let match, let text = value(match, kAXDocumentAttribute) as? String,
              let url = URL(string: text) else { return nil }
        return url.isFileURL ? url.path : text
    }

    static func texts(in image: CGImage, pointSize: CGSize) async -> [ScreenText] {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { line in
                guard let text = line.topCandidates(1).first?.string else { return nil }
                let box = line.boundingBox
                return ScreenText(text, CGRect(x: box.minX * pointSize.width,
                                               y: (1 - box.maxY) * pointSize.height,
                                               width: box.width * pointSize.width,
                                               height: box.height * pointSize.height))
            }
        }.value
    }
}
