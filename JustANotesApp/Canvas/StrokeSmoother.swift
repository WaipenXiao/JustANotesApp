import CoreGraphics
import Foundation
import PencilKit

/// Subtle, corner-preserving handwriting smoother for native `PKStroke`s.
/// Smooths high-frequency hand tremor while keeping sharp letter corners crisp and preserving
/// Apple Pencil pressure/calligraphy width variation and exact endpoints.
enum StrokeSmoother {
    /// - Parameters:
    ///   - stroke: The newly completed PencilKit stroke.
    ///   - amount: Normalized smoothing strength in `0.0 ... 1.0` (0 = off, 0.25 = subtle default, 1.0 = silky).
    static func smooth(_ stroke: PKStroke, amount: Double) -> PKStroke {
        let clampedAmount = max(0.0, min(1.0, amount))
        guard clampedAmount > 0.01 else { return stroke }

        let originalPoints = Array(stroke.path)
        let count = originalPoints.count
        guard count >= 5 else { return stroke }

        let originalLocations = originalPoints.map(\.location)
        var locs = originalLocations
        var sizes = originalPoints.map(\.size)

        // Subtle, progressive pass count (1 pass for light smoothing, up to 4 for maximum silkiness)
        let passes = max(1, Int(round(0.6 + clampedAmount * 3.4)))
        let baseBlend = CGFloat(0.18 + clampedAmount * 0.42)
        let maxDrift = CGFloat(1.0 + clampedAmount * 4.2)
        let sizeBlend = CGFloat(clampedAmount * 0.26)

        for _ in 0..<passes {
            var nextLocs = locs
            var nextSizes = sizes

            for i in 1..<(count - 1) {
                // Measure local turning angle so sharp intentional corners (A, M, N, E, 7...) stay sharp!
                let prev = locs[i - 1]
                let curr = locs[i]
                let next = locs[i + 1]

                let v1x = curr.x - prev.x
                let v1y = curr.y - prev.y
                let v2x = next.x - curr.x
                let v2y = next.y - curr.y
                let len1 = hypot(v1x, v1y)
                let len2 = hypot(v2x, v2y)

                let cornerFactor: CGFloat
                if len1 > 0.001 && len2 > 0.001 {
                    let dot = (v1x * v2x + v1y * v2y) / (len1 * len2)
                    // Straight/gentle curve (dot ~ 1) -> full smoothing; sharp turn (dot <= 0.1) -> preserve corner!
                    cornerFactor = max(0.10, min(1.0, (dot + 0.22) / 1.02))
                } else {
                    cornerFactor = 1.0
                }

                // 5-point Gaussian target in interior, 3-point near endpoints
                let targetX: CGFloat
                let targetY: CGFloat
                if i >= 2 && i <= count - 3 {
                    let p0 = locs[i - 2]
                    let p1 = locs[i - 1]
                    let p2 = locs[i]
                    let p3 = locs[i + 1]
                    let p4 = locs[i + 2]
                    targetX = 0.10 * p0.x + 0.22 * p1.x + 0.36 * p2.x + 0.22 * p3.x + 0.10 * p4.x
                    targetY = 0.10 * p0.y + 0.22 * p1.y + 0.36 * p2.y + 0.22 * p3.y + 0.10 * p4.y
                } else {
                    targetX = 0.25 * prev.x + 0.50 * curr.x + 0.25 * next.x
                    targetY = 0.25 * prev.y + 0.50 * curr.y + 0.25 * next.y
                }

                let blend = baseBlend * cornerFactor
                var candidateX = curr.x + (targetX - curr.x) * blend
                var candidateY = curr.y + (targetY - curr.y) * blend

                // Clamp drift relative to original point so tiny letters never collapse or deform
                let orig = originalLocations[i]
                let dx = candidateX - orig.x
                let dy = candidateY - orig.y
                let drift = hypot(dx, dy)
                if drift > maxDrift && drift > 0.001 {
                    let scale = maxDrift / drift
                    candidateX = orig.x + dx * scale
                    candidateY = orig.y + dy * scale
                }

                nextLocs[i] = CGPoint(x: candidateX, y: candidateY)

                // Gently smooth stroke width fluctuations for cleaner calligraphy tapers
                let avgW = 0.25 * sizes[i - 1].width + 0.50 * sizes[i].width + 0.25 * sizes[i + 1].width
                let avgH = 0.25 * sizes[i - 1].height + 0.50 * sizes[i].height + 0.25 * sizes[i + 1].height
                nextSizes[i] = CGSize(
                    width: sizes[i].width + (avgW - sizes[i].width) * sizeBlend,
                    height: sizes[i].height + (avgH - sizes[i].height) * sizeBlend
                )
            }

            locs = nextLocs
            sizes = nextSizes
        }

        var rebuiltPoints: [PKStrokePoint] = []
        rebuiltPoints.reserveCapacity(count)
        for i in 0..<count {
            let p = originalPoints[i]
            rebuiltPoints.append(
                PKStrokePoint(
                    location: locs[i],
                    timeOffset: p.timeOffset,
                    size: sizes[i],
                    opacity: p.opacity,
                    force: p.force,
                    azimuth: p.azimuth,
                    altitude: p.altitude
                )
            )
        }

        let newPath = PKStrokePath(controlPoints: rebuiltPoints, creationDate: stroke.path.creationDate)
        return PKStroke(ink: stroke.ink, path: newPath, transform: stroke.transform, mask: stroke.mask)
    }
}
