import CoreGraphics
import Foundation

public enum MarkKind: String, Sendable {
    case box, arrow, pen

    public var label: String {
        switch self {
        case .box: "框"
        case .arrow: "箭头"
        case .pen: "画笔"
        }
    }
}

/// One numbered mark. Coordinates are screen points with a top-left origin;
/// times are seconds since the audio recording started.
public struct Mark: Sendable, Equatable {
    public var number: Int
    public var kind: MarkKind
    public var from: CGPoint
    public var to: CGPoint
    public var start: Double
    public var end: Double
    /// The freehand path of a pen mark.
    public var points: [CGPoint]

    public init(number: Int, kind: MarkKind, from: CGPoint, to: CGPoint, start: Double, end: Double,
                points: [CGPoint] = []) {
        self.number = number
        self.kind = kind
        self.from = from
        self.to = to
        self.start = start
        self.end = end
        self.points = points
    }

    public var rect: CGRect {
        let corners = kind == .pen && !points.isEmpty ? points : [from, to]
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// A drag shorter than this is a click.
    public static let clickSlop: CGFloat = 6

    /// A bare click makes no mark.
    public var isDeliberate: Bool {
        hypot(rect.width, rect.height) >= Self.clickSlop
    }
}

/// A piece of recognized text with the time range reported by the recognizer.
public struct Token: Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(_ text: String, _ start: Double, _ end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public struct Interval: Sendable, Equatable {
    public var start: Double
    public var end: Double

    public init(_ start: Double, _ end: Double) {
        self.start = start
        self.end = end
    }
}
