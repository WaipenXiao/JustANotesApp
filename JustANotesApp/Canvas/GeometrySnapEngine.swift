import CoreGraphics
import Foundation
import PencilKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Geometric shapes recognized by Hold-to-Snap ("Modo geometría") with live interactive resizing before lift.
enum SnappedShape {
    case line(start: CGPoint, end: CGPoint)
    case circle(center: CGPoint, radius: CGFloat)
    case ellipse(center: CGPoint, rx: CGFloat, ry: CGFloat, rotation: CGFloat)
    case rectangle(center: CGPoint, width: CGFloat, height: CGFloat, rotation: CGFloat)
    case triangle(p1: CGPoint, p2: CGPoint, p3: CGPoint)

    /// Returns a live-adjusted shape as the user drags the Apple Pencil while still holding down after snap.
    func adjusted(to currentPointer: CGPoint, from initialPointer: CGPoint) -> (shape: SnappedShape, hitCardinalAngle: Bool) {
        switch self {
        case .line(let start, _):
            let dx = currentPointer.x - start.x
            let dy = currentPointer.y - start.y
            let length = max(6, hypot(dx, dy))
            let rawAngle = atan2(dy, dx)
            let (snappedAngle, didSnap) = GeometrySnapEngine.snapAngleToCardinals(rawAngle, toleranceDegrees: 4.5)
            let newEnd = CGPoint(
                x: start.x + cos(snappedAngle) * length,
                y: start.y + sin(snappedAngle) * length
            )
            return (.line(start: start, end: newEnd), didSnap)

        case .circle(let center, _):
            let r = max(8, hypot(currentPointer.x - center.x, currentPointer.y - center.y))
            return (.circle(center: center, radius: r), false)

        case .ellipse(let center, let rx, let ry, let rotation):
            let initDist = max(10, hypot(initialPointer.x - center.x, initialPointer.y - center.y))
            let currDist = max(8, hypot(currentPointer.x - center.x, currentPointer.y - center.y))
            let scale = max(0.2, min(6.0, currDist / initDist))
            return (.ellipse(center: center, rx: rx * scale, ry: ry * scale, rotation: rotation), false)

        case .rectangle(let center, let w, let h, let rotation):
            let initDist = max(10, hypot(initialPointer.x - center.x, initialPointer.y - center.y))
            let currDist = max(8, hypot(currentPointer.x - center.x, currentPointer.y - center.y))
            let scale = max(0.2, min(6.0, currDist / initDist))
            return (.rectangle(center: center, width: w * scale, height: h * scale, rotation: rotation), false)

        case .triangle(let p1, let p2, let p3):
            let centroid = CGPoint(x: (p1.x + p2.x + p3.x) / 3.0, y: (p1.y + p2.y + p3.y) / 3.0)
            let initDist = max(10, hypot(initialPointer.x - centroid.x, initialPointer.y - centroid.y))
            let currDist = max(8, hypot(currentPointer.x - centroid.x, currentPointer.y - centroid.y))
            let scale = max(0.2, min(6.0, currDist / initDist))
            func scalePt(_ p: CGPoint) -> CGPoint {
                CGPoint(x: centroid.x + (p.x - centroid.x) * scale, y: centroid.y + (p.y - centroid.y) * scale)
            }
            return (.triangle(p1: scalePt(p1), p2: scalePt(p2), p3: scalePt(p3)), false)
        }
    }

    /// Vector CGPath for real-time 120fps `CAShapeLayer` preview in logical document coordinates.
    func cgPath() -> CGPath {
        let path = CGMutablePath()
        switch self {
        case .line(let start, let end):
            path.move(to: start)
            path.addLine(to: end)

        case .circle(let center, let radius):
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

        case .ellipse(let center, let rx, let ry, let rotation):
            let transform = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: rotation)
            let rect = CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)
            path.addEllipse(in: rect, transform: transform)

        case .rectangle(let center, let w, let h, let rotation):
            let pts = rectangleCorners(center: center, width: w, height: h, rotation: rotation)
            path.move(to: pts[0])
            path.addLine(to: pts[1])
            path.addLine(to: pts[2])
            path.addLine(to: pts[3])
            path.closeSubpath()

        case .triangle(let p1, let p2, let p3):
            path.move(to: p1)
            path.addLine(to: p2)
            path.addLine(to: p3)
            path.closeSubpath()
        }
        return path
    }

    /// Builds a 100% genuine native `PKStroke` using the exact active ink & visible point size
    /// (fully erasable, lassoable, PDF-exportable). Guarantees strictly distinct control points so PencilKit never drops it.
    func makePKStroke(ink: PKInk, pointSize: CGSize) -> PKStroke {
        let samples = deduplicatedPoints(sampledStrokePoints())
        let safeSize = CGSize(width: max(2.4, pointSize.width), height: max(2.4, pointSize.height))
        let strokePoints: [PKStrokePoint] = samples.enumerated().map { idx, pt in
            PKStrokePoint(
                location: pt,
                timeOffset: TimeInterval(idx) * 0.005,
                size: safeSize,
                opacity: 1.0,
                force: 1.0,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        let strokePath = PKStrokePath(controlPoints: strokePoints, creationDate: Date())
        return PKStroke(ink: ink, path: strokePath)
    }

    private func deduplicatedPoints(_ pts: [CGPoint]) -> [CGPoint] {
        guard !pts.isEmpty else { return [] }
        var out: [CGPoint] = [pts[0]]
        for i in 1..<pts.count {
            let prev = out[out.count - 1]
            if hypot(pts[i].x - prev.x, pts[i].y - prev.y) >= 0.4 {
                out.append(pts[i])
            }
        }
        if out.count == 1 {
            out.append(CGPoint(x: out[0].x + 1.0, y: out[0].y))
        }
        return out
    }

    private func sampledStrokePoints() -> [CGPoint] {
        switch self {
        case .line(let start, let end):
            return sampleSegment(from: start, to: end, step: 4.0, includeEnd: true)

        case .circle(let center, let radius):
            let circumference = 2 * .pi * max(8, radius)
            let segments = max(48, min(180, Int(circumference / 3.5)))
            return (0...segments).map { i in
                let a = (CGFloat(i) / CGFloat(segments)) * 2 * .pi
                return CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
            }

        case .ellipse(let center, let rx, let ry, let rotation):
            let approxPerim = .pi * (3 * (rx + ry) - sqrt((3 * rx + ry) * (rx + 3 * ry)))
            let segments = max(56, min(200, Int(max(40, approxPerim) / 3.5)))
            let cosR = cos(rotation)
            let sinR = sin(rotation)
            return (0...segments).map { i in
                let a = (CGFloat(i) / CGFloat(segments)) * 2 * .pi
                let lx = cos(a) * rx
                let ly = sin(a) * ry
                return CGPoint(
                    x: center.x + lx * cosR - ly * sinR,
                    y: center.y + lx * sinR + ly * cosR
                )
            }

        case .rectangle(let center, let w, let h, let rotation):
            let corners = rectangleCorners(center: center, width: w, height: h, rotation: rotation)
            return sampleSharpClosedPolygon(corners)

        case .triangle(let p1, let p2, let p3):
            return sampleSharpClosedPolygon([p1, p2, p3])
        }
    }

    /// Places tiny 0.9pt corner anchor points right before/after each vertex so PencilKit's B-spline renders
    /// crisp 90°/acute corners WITHOUT ever emitting zero-distance duplicate points.
    private func sampleSharpClosedPolygon(_ corners: [CGPoint]) -> [CGPoint] {
        guard corners.count >= 3 else { return corners }
        var out: [CGPoint] = []
        for i in 0..<corners.count {
            let a = corners[i]
            let b = corners[(i + 1) % corners.count]
            let segLen = hypot(b.x - a.x, b.y - a.y)
            guard segLen > 1.0 else { continue }
            let ux = (b.x - a.x) / segLen
            let uy = (b.y - a.y) / segLen
            let cornerInset = min(1.2, segLen * 0.15)

            out.append(a)
            let insetStart = CGPoint(x: a.x + ux * cornerInset, y: a.y + uy * cornerInset)
            let insetEnd = CGPoint(x: b.x - ux * cornerInset, y: b.y - uy * cornerInset)
            out.append(contentsOf: sampleSegment(from: insetStart, to: insetEnd, step: 5.0, includeEnd: true))
        }
        out.append(corners[0])
        return out
    }

    private func sampleSegment(from a: CGPoint, to b: CGPoint, step: CGFloat, includeEnd: Bool) -> [CGPoint] {
        let dist = hypot(b.x - a.x, b.y - a.y)
        let steps = max(2, min(140, Int(ceil(dist / max(1, step)))))
        let upper = includeEnd ? steps : (steps - 1)
        return (0...upper).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
    }

    private func rectangleCorners(center: CGPoint, width: CGFloat, height: CGFloat, rotation: CGFloat) -> [CGPoint] {
        let hw = width * 0.5
        let hh = height * 0.5
        let cosR = cos(rotation)
        let sinR = sin(rotation)
        let locals = [
            CGPoint(x: -hw, y: -hh),
            CGPoint(x: hw, y: -hh),
            CGPoint(x: hw, y: hh),
            CGPoint(x: -hw, y: hh)
        ]
        return locals.map { p in
            CGPoint(
                x: center.x + p.x * cosR - p.y * sinR,
                y: center.y + p.x * sinR + p.y * cosR
            )
        }
    }
}

enum GeometrySnapEngine {
    static func snapAngleToCardinals(_ angle: CGFloat, toleranceDegrees: CGFloat) -> (angle: CGFloat, didSnap: Bool) {
        let step = CGFloat.pi / 4.0 // 0°, 45°, 90°, 135°, 180°...
        let nearest = round(angle / step) * step
        let tolRad = toleranceDegrees * .pi / 180.0
        if abs(angle - nearest) <= tolRad {
            return (nearest, true)
        }
        return (angle, false)
    }

    static func recognize(points: [CGPoint]) -> SnappedShape? {
        guard points.count >= 6 else { return nil }
        guard let first = points.first, let last = points.last else { return nil }

        var arcLength: CGFloat = 0
        for i in 1..<points.count {
            arcLength += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        guard arcLength >= 20 else { return nil }

        let chord = hypot(last.x - first.x, last.y - first.y)

        // 1. Straight Line Detection
        if chord >= 18 {
            let maxDev = maxDistanceToSegment(points: points, a: first, b: last)
            if (maxDev / chord) <= 0.14 && (arcLength / chord) <= 1.22 {
                let rawAngle = atan2(last.y - first.y, last.x - first.x)
                let (snappedAngle, _) = snapAngleToCardinals(rawAngle, toleranceDegrees: 5.5)
                let snappedEnd = CGPoint(
                    x: first.x + cos(snappedAngle) * chord,
                    y: first.y + sin(snappedAngle) * chord
                )
                return .line(start: first, end: snappedEnd)
            }
        }

        // 2. Closed Shape Detection (Circle, Oval, Square, Rectangle, Triangle)
        let bbox = boundingBox(of: points)
        let diag = hypot(bbox.width, bbox.height)
        guard diag >= 22 else { return nil }

        let closureGap = hypot(last.x - first.x, last.y - first.y)
        let isClosed = closureGap <= max(46, diag * 0.42) && arcLength >= max(46, diag * 1.85)
        guard isClosed else {
            // Open mostly-straight line fallback
            if chord >= 20 && (arcLength / chord) <= 1.32 {
                let rawAngle = atan2(last.y - first.y, last.x - first.x)
                let (snappedAngle, _) = snapAngleToCardinals(rawAngle, toleranceDegrees: 5.5)
                let snappedEnd = CGPoint(
                    x: first.x + cos(snappedAngle) * chord,
                    y: first.y + sin(snappedAngle) * chord
                )
                return .line(start: first, end: snappedEnd)
            }
            return nil
        }

        // Compute principal axis via PCA on uniformly resampled points
        let resampled = resample(points: points, targetCount: 64)
        let rawAngle = principalAxisAngle(of: resampled)
        let (alignedAngle, _) = snapAngleToCardinals(rawAngle, toleranceDegrees: 10.0)

        let cosA = cos(-alignedAngle)
        let sinA = sin(-alignedAngle)
        let centroid = meanPoint(of: resampled)
        let locals = resampled.map { p -> CGPoint in
            let dx = p.x - centroid.x
            let dy = p.y - centroid.y
            return CGPoint(x: dx * cosA - dy * sinA, y: dx * sinA + dy * cosA)
        }
        let localBox = boundingBox(of: locals)
        let rx = max(6, localBox.width * 0.5)
        let ry = max(6, localBox.height * 0.5)
        let localMid = CGPoint(x: localBox.midX, y: localBox.midY)

        // True geometric center back in world space
        let cosP = cos(alignedAngle)
        let sinP = sin(alignedAngle)
        let center = CGPoint(
            x: centroid.x + localMid.x * cosP - localMid.y * sinP,
            y: centroid.y + localMid.x * sinP + localMid.y * cosP
        )

        let centeredLocals = locals.map { CGPoint(x: $0.x - localMid.x, y: $0.y - localMid.y) }

        // Compare normalized fit errors: Ellipse vs Rectangle vs Triangle
        let ellipseErr = meanEllipseError(centeredLocals, rx: rx, ry: ry)
        let rectErr = meanRectangleError(centeredLocals, rx: rx, ry: ry)

        // Check Triangle via closed Douglas-Peucker simplification
        let simplified = simplifyClosedPolygon(points, epsilon: diag * 0.065)
        if simplified.count == 3 {
            let triErr = meanPolygonError(resampled, vertices: simplified, normScale: min(rx, ry))
            if triErr < min(ellipseErr, rectErr) * 0.88 && triErr <= 0.24 {
                return .triangle(p1: simplified[0], p2: simplified[1], p3: simplified[2])
            }
        }

        // Choose cleanly between Rectangle/Square and Circle/Oval
        if rectErr < ellipseErr && rectErr <= 0.24 {
            var w = rx * 2.0
            var h = ry * 2.0
            if min(w, h) / max(w, h) >= 0.84 {
                let side = (w + h) * 0.5
                w = side
                h = side
            }
            return .rectangle(center: center, width: w, height: h, rotation: alignedAngle)
        } else if ellipseErr <= 0.28 {
            if min(rx, ry) / max(rx, ry) >= 0.82 {
                return .circle(center: center, radius: (rx + ry) * 0.5)
            } else {
                return .ellipse(center: center, rx: rx, ry: ry, rotation: alignedAngle)
            }
        }

        return nil
    }

    // MARK: - Math Utilities

    private static func boundingBox(of points: [CGPoint]) -> CGRect {
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for p in points {
            if p.x < minX { minX = p.x }
            if p.y < minY { minY = p.y }
            if p.x > maxX { maxX = p.x }
            if p.y > maxY { maxY = p.y }
        }
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    private static func meanPoint(of points: [CGPoint]) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        var sx: CGFloat = 0, sy: CGFloat = 0
        for p in points { sx += p.x; sy += p.y }
        return CGPoint(x: sx / CGFloat(points.count), y: sy / CGFloat(points.count))
    }

    private static func principalAxisAngle(of points: [CGPoint]) -> CGFloat {
        let c = meanPoint(of: points)
        var sxx: CGFloat = 0, syy: CGFloat = 0, sxy: CGFloat = 0
        for p in points {
            let dx = p.x - c.x
            let dy = p.y - c.y
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }
        return 0.5 * atan2(2.0 * sxy, sxx - syy)
    }

    private static func resample(points: [CGPoint], targetCount: Int) -> [CGPoint] {
        guard points.count >= 2, targetCount >= 2 else { return points }
        var cumLen: [CGFloat] = [0]
        cumLen.reserveCapacity(points.count)
        for i in 1..<points.count {
            cumLen.append(cumLen[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        let total = cumLen.last ?? 0
        guard total > 0.001 else { return points }

        var result: [CGPoint] = []
        result.reserveCapacity(targetCount)
        var j = 1
        for k in 0..<targetCount {
            let targetD = (CGFloat(k) / CGFloat(targetCount - 1)) * total
            while j < cumLen.count - 1 && cumLen[j] < targetD {
                j += 1
            }
            let segLen = max(0.0001, cumLen[j] - cumLen[j - 1])
            let t = max(0, min(1, (targetD - cumLen[j - 1]) / segLen))
            let a = points[j - 1]
            let b = points[j]
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }

    private static func maxDistanceToSegment(points: [CGPoint], a: CGPoint, b: CGPoint) -> CGFloat {
        var maxD: CGFloat = 0
        for p in points {
            let d = pointToSegmentDistance(p, a, b)
            if d > maxD { maxD = d }
        }
        return maxD
    }

    private static func pointToSegmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0.0001 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private static func meanEllipseError(_ locals: [CGPoint], rx: CGFloat, ry: CGFloat) -> CGFloat {
        guard !locals.isEmpty else { return 1 }
        var err: CGFloat = 0
        for p in locals {
            let normR = hypot(p.x / max(1, rx), p.y / max(1, ry))
            err += abs(normR - 1.0)
        }
        return err / CGFloat(locals.count)
    }

    private static func meanRectangleError(_ locals: [CGPoint], rx: CGFloat, ry: CGFloat) -> CGFloat {
        guard !locals.isEmpty else { return 1 }
        let scale = max(1, min(rx, ry))
        var err: CGFloat = 0
        for p in locals {
            let ax = abs(p.x)
            let ay = abs(p.y)
            let dToHoriz = abs(ay - ry) + max(0, ax - rx)
            let dToVert = abs(ax - rx) + max(0, ay - ry)
            err += min(dToHoriz, dToVert) / scale
        }
        return err / CGFloat(locals.count)
    }

    private static func meanPolygonError(_ points: [CGPoint], vertices: [CGPoint], normScale: CGFloat) -> CGFloat {
        guard !points.isEmpty, vertices.count >= 3 else { return 1 }
        let scale = max(1, normScale)
        var err: CGFloat = 0
        for p in points {
            var best = CGFloat.greatestFiniteMagnitude
            for i in 0..<vertices.count {
                let d = pointToSegmentDistance(p, vertices[i], vertices[(i + 1) % vertices.count])
                if d < best { best = d }
            }
            err += best / scale
        }
        return err / CGFloat(points.count)
    }

    private static func simplifyClosedPolygon(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count >= 4 else { return points }
        var closed = points
        if let first = points.first, let last = points.last, hypot(first.x - last.x, first.y - last.y) > 2 {
            closed.append(first)
        }
        var simplified = douglasPeucker(closed, epsilon: epsilon)
        if simplified.count > 1,
           let first = simplified.first,
           let last = simplified.last,
           hypot(first.x - last.x, first.y - last.y) <= epsilon * 1.4 {
            simplified.removeLast()
        }
        return simplified
    }

    private static func douglasPeucker(_ pts: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard pts.count >= 3 else { return pts }
        var maxDist: CGFloat = 0
        var index = 0
        let first = pts[0]
        let last = pts[pts.count - 1]

        for i in 1..<(pts.count - 1) {
            let d = pointToSegmentDistance(pts[i], first, last)
            if d > maxDist {
                maxDist = d
                index = i
            }
        }

        if maxDist > epsilon {
            let left = douglasPeucker(Array(pts[0...index]), epsilon: epsilon)
            let right = douglasPeucker(Array(pts[index..<pts.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        } else {
            return [first, last]
        }
    }
}

/// Passive simultaneous gesture observer on `PKCanvasView` that watches single-stylus strokes at 240Hz
/// without ever interfering with PencilKit's native drawing recognizer until Hold-to-Snap activates.
final class ShapeHoldObserverGesture: UIGestureRecognizer {
    var acceptFingerTouches: Bool = false
    var onTouchBegan: ((UITouch) -> Void)?
    var onTouchMoved: ((UITouch) -> Void)?
    var onTouchEnded: ((UITouch) -> Void)?
    var onTouchCancelled: (() -> Void)?

    private weak var trackedTouch: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if trackedTouch != nil || touches.count > 1 {
            // Multi-touch (e.g. pinch/scroll) — cancel any tracked single-stroke hold
            if trackedTouch != nil {
                trackedTouch = nil
                onTouchCancelled?()
                state = .cancelled
            } else {
                state = .failed
            }
            return
        }
        guard let touch = touches.first else { return }
        if touch.type != .pencil && !acceptFingerTouches {
            state = .failed
            return
        }
        trackedTouch = touch
        state = .began
        onTouchBegan?(touch)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let tracked = trackedTouch, touches.contains(tracked) else { return }
        state = .changed
        onTouchMoved?(tracked)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let tracked = trackedTouch, touches.contains(tracked) else { return }
        trackedTouch = nil
        onTouchEnded?(tracked)
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        if trackedTouch != nil {
            trackedTouch = nil
            onTouchCancelled?()
        }
        state = .cancelled
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
    }
}
