import UIKit
import CoreGraphics

/// Command types emitted by the shared C++ core (`mathnote::ink::CommandType`).
enum InkCommandKind: Int32 {
    case moveTo = 1
    case lineTo = 2
    case close = 3
    case circle = 4
    case rect = 5
}

/// Geometry produced by the shared C++ core for one stroke, plus a padded bounding box.
struct StrokeGeometry {
    let commands: [MNInkCommand]
    let bounds: CGRect
}

/// Bounded in-memory cache so committed strokes are only converted through the C++ core once
/// (page redraws, thumbnails and live redraws all reuse the same geometry).
final class StrokeGeometryCache {
    static let shared = StrokeGeometryCache()

    private final class Box {
        let geometry: StrokeGeometry
        init(_ geometry: StrokeGeometry) { self.geometry = geometry }
    }

    private let cache = NSCache<NSString, Box>()

    private init() {
        cache.countLimit = 900
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func geometry(for stroke: InkStroke) -> StrokeGeometry {
        let key = Self.key(for: stroke) as NSString
        if let cached = cache.object(forKey: key) {
            return cached.geometry
        }
        let commands = InkRenderer.rawCommands(tool: stroke.tool, size: stroke.size, points: stroke.points)
        let geometry = StrokeGeometry(commands: commands, bounds: InkRenderer.paddedBounds(for: stroke))
        let cost = max(64, commands.count * MemoryLayout<MNInkCommand>.stride)
        cache.setObject(Box(geometry), forKey: key, cost: cost)
        return geometry
    }

    /// The key covers id, tool, size and a fingerprint of points spread across the stroke, so
    /// two strokes can never collide even if imported JSON reuses ids or mutates middle points.
    private static func key(for stroke: InkStroke) -> String {
        let points = stroke.points
        let count = points.count
        func sample(_ index: Int) -> String {
            guard index >= 0, index < count else { return "-" }
            let point = points[index]
            return "\(point.x),\(point.y),\(point.pressure)"
        }
        let fingerprint = [0, count / 4, count / 2, (count * 3) / 4, count - 1]
            .map(sample)
            .joined(separator: ";")
        return "\(stroke.id)|\(stroke.tool.rawValue)|\(stroke.size)|\(count)|\(fingerprint)"
    }
}

/// Converts shared-core commands into Core Graphics fills.
///
/// * Pen / ballpoint / fountain: variable-width outline polygon from the core plus two round
///   end caps (Circle commands), filled opaque with one fill per sub-path group so overlapping
///   caps never cut holes.
/// * Highlighter: flat-capped polygon (or a Rect for a dot), filled once with alpha 0.45 so
///   self-overlaps never darken.
enum InkRenderer {
    // MARK: Bridge

    /// Packs points to `[x, y, pressure, timestamp] * n` and asks the ObjC++ bridge to run
    /// `mathnote::ink::buildStrokeCommands` from `android/core/ink_core.cpp`.
    static func rawCommands(tool: InkBrush, size: Double, points: [InkPoint]) -> [MNInkCommand] {
        let count = points.count
        guard count > 0 else { return [] }

        var packed = [Double](repeating: 0, count: count * 4)
        for index in 0..<count {
            let point = points[index]
            let base = index * 4
            packed[base] = point.x
            packed[base + 1] = point.y
            packed[base + 2] = point.pressure
            packed[base + 3] = point.timestamp
        }

        let data: Data = packed.withUnsafeBufferPointer { buffer in
            MNInkBuildStrokeCommands(buffer.baseAddress, UInt(count), Int32(tool.rawValue), size)
        }

        let stride = MemoryLayout<MNInkCommand>.stride
        let commandCount = data.count / stride
        guard commandCount > 0 else { return [] }

        var commands = [MNInkCommand]()
        commands.reserveCapacity(commandCount)
        data.withUnsafeBytes { raw in
            for index in 0..<commandCount {
                commands.append(raw.loadUnaligned(fromByteOffset: index * stride, as: MNInkCommand.self))
            }
        }
        return commands
    }

    static func geometry(for stroke: InkStroke) -> StrokeGeometry {
        StrokeGeometryCache.shared.geometry(for: stroke)
    }

    /// Builds geometry for a stroke that is still changing (live stroke); never cached.
    static func liveGeometry(for stroke: InkStroke) -> StrokeGeometry {
        StrokeGeometry(commands: rawCommands(tool: stroke.tool, size: stroke.size, points: stroke.points),
                       bounds: paddedBounds(for: stroke))
    }

    // MARK: Drawing

    /// Draws one stroke in the current Core Graphics user space (document coordinates).
    static func draw(_ stroke: InkStroke, in ctx: CGContext, geometry: StrokeGeometry? = nil) {
        let commands = geometry?.commands ?? InkRenderer.geometry(for: stroke).commands
        fill(commands: commands, tool: stroke.tool, colorHex: stroke.color, in: ctx)
    }

    static func fill(commands: [MNInkCommand], tool: InkBrush, colorHex: String, in ctx: CGContext) {
        guard !commands.isEmpty else { return }
        let color = UIColor(hex: colorHex) ?? UIColor(white: 0.14, alpha: 1)
        let alpha: CGFloat = tool == .highlighter ? Theme.highlighterAlpha : 1.0

        let body = CGMutablePath()
        let extras = CGMutablePath()
        var hasBody = false

        for command in commands {
            guard let kind = InkCommandKind(rawValue: command.type) else { continue }
            let v = command.values
            switch kind {
            case .moveTo:
                body.move(to: CGPoint(x: v.0, y: v.1))
                hasBody = true
            case .lineTo:
                if hasBody { body.addLine(to: CGPoint(x: v.0, y: v.1)) }
            case .close:
                if hasBody { body.closeSubpath() }
            case .circle:
                let radius = max(CGFloat(v.2), 0.2)
                extras.addEllipse(in: CGRect(x: CGFloat(v.0) - radius,
                                             y: CGFloat(v.1) - radius,
                                             width: radius * 2,
                                             height: radius * 2))
            case .rect:
                extras.addRect(CGRect(x: CGFloat(v.0), y: CGFloat(v.1),
                                      width: CGFloat(v.2), height: CGFloat(v.3)))
            }
        }

        guard !body.isEmpty || !extras.isEmpty else { return }
        ctx.saveGState()
        ctx.setShouldAntialias(true)
        ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
        if !body.isEmpty {
            ctx.addPath(body)
            ctx.fillPath()
        }
        if !extras.isEmpty {
            ctx.addPath(extras)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// Draws every stroke of a page in the current user space. `sizeBoost` thickens strokes
    /// for small thumbnails so miniature previews stay legible (the stored data is untouched).
    static func drawPage(_ page: NotePage, in ctx: CGContext, sizeBoost: CGFloat = 1.0) {
        for stroke in page.strokes {
            if sizeBoost > 1.001 {
                var adjusted = stroke
                let factor = stroke.tool == .highlighter ? min(sizeBoost, 2.6) : sizeBoost
                adjusted.size = stroke.size * Double(factor)
                draw(adjusted, in: ctx)
            } else {
                draw(stroke, in: ctx)
            }
        }
    }

    /// How much to thicken strokes when a page is rendered at `scale` (thumbnail scale).
    static func thumbnailBoost(forScale scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return 1 }
        return min(max(0.85 / (scale * 3.0), 1.0), 6.0)
    }

    // MARK: Geometry helpers

    /// Extra radius around a stroke's center line so thin strokes are easy to hit with the eraser.
    static func hitPadding(for stroke: InkStroke) -> CGFloat {
        let base: Double = stroke.tool == .highlighter ? 7.0 : 2.7
        return CGFloat(base * stroke.size)
    }

    /// Padded bounding box of the raw points (document coordinates).
    static func paddedBounds(for stroke: InkStroke) -> CGRect {
        guard let first = stroke.points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in stroke.points.dropFirst() {
            if point.x < minX { minX = point.x }
            if point.x > maxX { maxX = point.x }
            if point.y < minY { minY = point.y }
            if point.y > maxY { maxY = point.y }
        }
        let pad = Double(hitPadding(for: stroke)) + 1.5
        return CGRect(x: minX - pad, y: minY - pad,
                      width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
    }

    /// Generous invalidation rectangle (document coordinates) for redrawing a stroke: raw point
    /// bounds padded for stroke width, round caps, antialiasing and a segment-proportional
    /// margin that also covers Catmull-Rom overshoot on sparse, sharply turning samples.
    static func dirtyBounds(for stroke: InkStroke) -> CGRect {
        var maxSegment: Double = 0
        let points = stroke.points
        if points.count > 1 {
            for index in 1..<points.count {
                let a = points[index - 1]
                let b = points[index]
                let segment = hypot(b.x - a.x, b.y - a.y)
                if segment > maxSegment { maxSegment = segment }
            }
        }
        let overshootPad = CGFloat(max(26.0, 0.35 * maxSegment))
        return paddedBounds(for: stroke).insetBy(dx: -overshootPad, dy: -overshootPad)
    }

    /// Whole-stroke eraser hit test: true when `point` is within `radius` of any sampled
    /// segment (or the single point) of the stroke.
    static func hitTest(stroke: InkStroke, at point: CGPoint, radius: CGFloat) -> Bool {
        guard !stroke.points.isEmpty else { return false }
        let threshold = radius + hitPadding(for: stroke)
        guard paddedBounds(for: stroke).insetBy(dx: -radius, dy: -radius).contains(point) else { return false }

        let points = stroke.points
        if points.count == 1 {
            let p = points[0]
            return hypot(CGFloat(p.x) - point.x, CGFloat(p.y) - point.y) <= threshold
        }

        var previous = points[0]
        for index in 1..<points.count {
            let current = points[index]
            let a = CGPoint(x: previous.x, y: previous.y)
            let b = CGPoint(x: current.x, y: current.y)
            if distance(from: point, toSegment: a, b) <= threshold {
                return true
            }
            previous = current
        }
        return false
    }

    private static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 1e-9 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        var t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        t = min(max(t, 0), 1)
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }
}
