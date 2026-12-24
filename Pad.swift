import CoreGraphics

/// One finger on the trackpad. x and y run 0...1 from the bottom left.
struct Touch: Equatable {
    var id: Int
    var x: CGFloat
    var y: CGFloat
}

enum Side { case left, right }

/// Turns finger positions into slider moves, button taps and drawn shapes. The pad stays on while
/// you work, so anything that isn't clearly meant for it goes to macOS until every finger lifts.
struct PadEngine {
    static let edge: CGFloat = 0.1, top: CGFloat = 0.8, aspect: CGFloat = 1.6, buttons = 3

    enum Mode: Equatable {
        case idle, system
        case slider(Side, start: CGPoint, lastY: CGFloat, sliding: Bool)
        case button(Int, start: CGPoint)
        case draw([CGPoint], moved: Bool)
    }
    enum Output: Equatable {
        case slide(Side, CGFloat)
        case press(Int)
        case shape([CGPoint])
    }

    private(set) var mode = Mode.idle
    private var finger: Int?

    /// Whether the pad, not macOS, is using the current touch.
    var ownsTouch: Bool { mode != .idle && mode != .system }
    /// A finger that hasn't slid or drawn anything yet: a click here is still an ordinary click.
    var isResting: Bool {
        switch mode {
        case .draw(_, moved: false), .slider(_, _, _, sliding: false): true
        default: false
        }
    }

    mutating func handToSystem() { mode = .system }

    /// With `shapes` off, the middle of the trackpad moves the pointer as usual.
    mutating func update(_ touches: [Touch], shapes: Bool) -> [Output] {
        if touches.count > 1 { mode = .system; finger = nil; return [] }
        guard let touch = touches.first else { return lift() }
        if mode == .system { return [] }
        // A quick second tap can arrive without an empty frame in between.
        let ended = finger != nil && finger != touch.id ? lift() : []
        finger = touch.id
        return ended + move(touch, shapes: shapes)
    }

    private mutating func lift() -> [Output] {
        defer { mode = .idle; finger = nil }
        switch mode {
        case .button(let index, _): return [.press(index)]
        case .draw(let points, moved: true): return [.shape(points)]
        default: return []
        }
    }

    private mutating func move(_ t: Touch, shapes: Bool) -> [Output] {
        let point = CGPoint(x: t.x * Self.aspect, y: t.y)
        func distance(_ start: CGPoint) -> CGFloat { hypot(point.x - start.x, point.y - start.y) }
        switch mode {
        case .idle:
            if t.y > Self.top { mode = .button(min(Self.buttons - 1, Int(t.x * CGFloat(Self.buttons))), start: point) }
            else if t.x < Self.edge { mode = .slider(.left, start: point, lastY: t.y, sliding: false) }
            else if t.x > 1 - Self.edge { mode = .slider(.right, start: point, lastY: t.y, sliding: false) }
            else { mode = shapes ? .draw([point], moved: false) : .system }
        case .slider(let side, let start, let lastY, let sliding):
            if !sliding {
                guard distance(start) > 0.02 else { return [] }
                // Heading sideways: that's the pointer being moved, not a slide.
                if abs(point.x - start.x) > abs(point.y - start.y) { mode = .system; return [] }
            }
            mode = .slider(side, start: start, lastY: t.y, sliding: true)
            return t.y == lastY ? [] : [.slide(side, t.y - lastY)]
        case .button(_, let start):
            if distance(start) > 0.06 { mode = .system }
        case .draw(let points, let moved):
            mode = .draw(points + [point], moved: moved || distance(points[0]) > 0.05)
        case .system: break
        }
        return []
    }
}

enum Shape: String, CaseIterable, Codable {
    case circle = "Circle", tick = "Tick", z = "Z", up = "Swipe Up", down = "Swipe Down"

    /// Strokes to compare with, y up. A circle can start anywhere and go either way round.
    private var strokes: [[CGPoint]] {
        func p(_ v: [(CGFloat, CGFloat)]) -> [CGPoint] { v.map { CGPoint(x: $0.0, y: $0.1) } }
        switch self {
        case .circle:
            return (0..<16).flatMap { start in [1.0, -1.0].map { way in
                (0...32).map { i in
                    let a = 2 * Double.pi * (Double(start) / 16 + way * Double(i) / 32)
                    return CGPoint(x: cos(a), y: sin(a))
                }
            } }
        case .tick: return [p([(0, 0.4), (0.35, 0), (1, 1)]), p([(0, 0.4), (0.25, 0), (0.7, 1)]), p([(0, 0.3), (0.3, 0), (1, 0.7)])]
        case .z: return [p([(0, 1), (1, 1), (0, 0), (1, 0)]), p([(0, 0.7), (1, 0.7), (0, 0), (1, 0)]), p([(0, 1), (0.7, 1), (0, 0), (0.7, 0)])]
        case .up: return [p([(0, 0), (0, 1)])]
        case .down: return [p([(0, 1), (0, 0)])]
        }
    }

    private static let templates = allCases.flatMap { shape in shape.strokes.map { (shape, normalize($0)) } }

    /// The shape a stroke clearly matches, or nil: doing nothing beats doing the wrong thing.
    static func recognize(_ stroke: [CGPoint]) -> Shape? {
        let points = normalize(stroke)
        guard !points.isEmpty else { return nil }
        let best = templates.map { shape, template in
            (shape, zip(points, template).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } / CGFloat(points.count))
        }.min { $0.1 < $1.1 }
        return best.flatMap { $0.1 < 0.13 ? $0.0 : nil }
    }

    /// 48 evenly spaced points, centered, with the longer side scaled to 1.
    private static func normalize(_ stroke: [CGPoint]) -> [CGPoint] {
        let count = 48
        let lengths = zip(stroke, stroke.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return [] }
        var points: [CGPoint] = [], segment = 0, before: CGFloat = 0
        for i in 0..<count {
            let target = total * CGFloat(i) / CGFloat(count - 1)
            while segment < lengths.count - 1, before + lengths[segment] < target { before += lengths[segment]; segment += 1 }
            let t = lengths[segment] > 0 ? min(1, (target - before) / lengths[segment]) : 0
            let a = stroke[segment], b = stroke[segment + 1]
            points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        let xs = points.map(\.x), ys = points.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        let cx = xs.reduce(0, +) / CGFloat(count), cy = ys.reduce(0, +) / CGFloat(count)
        return points.map { CGPoint(x: ($0.x - cx) / size, y: ($0.y - cy) / size) }
    }
}
