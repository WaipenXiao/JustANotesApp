import CoreGraphics
import UIKit

/// Renders crisp, Apple PencilKit-grade vertical tool illustrations (44 × 156 pt, Retina)
/// for `PKToolPickerCustomItem` so every pen/highlighter in the floating Liquid Glass dock
/// and Apple Pencil Pro Squeeze arc shows its own independent, exact color and nib silhouette.
enum DockToolRenderer {
    static func renderToolImage(kind: DockToolKind, color: UIColor) -> UIImage {
        let size = CGSize(width: 44, height: 156)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 0 // Device native Retina scale (@2x / @3x)

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)

            switch kind {
            case .pen:
                drawClassicPen(in: cg, size: size, color: color)
            case .monoline:
                drawMonolinePen(in: cg, size: size, color: color)
            case .fountainPen:
                drawFountainPen(in: cg, size: size, color: color)
            case .marker:
                drawHighlighter(in: cg, size: size, color: color)
            case .pencil:
                drawPencil(in: cg, size: size, color: color)
            case .crayon:
                drawCrayon(in: cg, size: size, color: color)
            case .watercolor:
                drawWatercolorBrush(in: cg, size: size, color: color)
            case .eraser, .lasso, .ruler:
                drawClassicPen(in: cg, size: size, color: color)
            }
        }
    }

    // MARK: - Helpers

    private static func fillLinearGradient(
        in cg: CGContext,
        path: CGPath,
        colors: [UIColor],
        locations: [CGFloat],
        start: CGPoint,
        end: CGPoint
    ) {
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let cgColors = colors.map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locations) {
            cg.drawLinearGradient(gradient, start: start, end: end, options: [])
        }
        cg.restoreGState()
    }

    private static func shadeColor(_ color: UIColor, factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            color.getWhite(&w, alpha: &a)
            r = w; g = w; b = w
        }
        return UIColor(
            red: max(0, min(1, r * factor)),
            green: max(0, min(1, g * factor)),
            blue: max(0, min(1, b * factor)),
            alpha: a
        )
    }

    private static func tintHighlight(_ color: UIColor, amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            color.getWhite(&w, alpha: &a)
            r = w; g = w; b = w
        }
        return UIColor(
            red: min(1, r + (1 - r) * amount),
            green: min(1, g + (1 - g) * amount),
            blue: min(1, b + (1 - b) * amount),
            alpha: a
        )
    }

    private static func drawMetallicBarrel(in cg: CGContext, rect: CGRect, cornerRadius: CGFloat = 2) {
        let barrelPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius).cgPath
        fillLinearGradient(
            in: cg,
            path: barrelPath,
            colors: [
                UIColor(white: 0.16, alpha: 1),
                UIColor(white: 0.30, alpha: 1),
                UIColor(white: 0.20, alpha: 1),
                UIColor(white: 0.11, alpha: 1)
            ],
            locations: [0.0, 0.32, 0.72, 1.0],
            start: CGPoint(x: rect.minX, y: rect.midY),
            end: CGPoint(x: rect.maxX, y: rect.midY)
        )

        // Crisp subtle rim
        cg.saveGState()
        cg.addPath(barrelPath)
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
        cg.setLineWidth(0.75)
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawColorBand(in cg: CGContext, rect: CGRect, color: UIColor) {
        let bandPath = UIBezierPath(rect: rect).cgPath
        fillLinearGradient(
            in: cg,
            path: bandPath,
            colors: [
                shadeColor(color, factor: 0.74),
                tintHighlight(color, amount: 0.24),
                color,
                shadeColor(color, factor: 0.62)
            ],
            locations: [0.0, 0.30, 0.66, 1.0],
            start: CGPoint(x: rect.minX, y: rect.midY),
            end: CGPoint(x: rect.maxX, y: rect.midY)
        )

        // Subtle separator lines top & bottom of color ring
        cg.saveGState()
        cg.setStrokeColor(UIColor(white: 0.0, alpha: 0.30).cgColor)
        cg.setLineWidth(0.8)
        cg.move(to: CGPoint(x: rect.minX, y: rect.minY))
        cg.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        cg.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        cg.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        cg.strokePath()
        cg.restoreGState()
    }

    // MARK: - Tool Silhouettes

    /// Classic Ballpoint / Gel Pen (.pen)
    private static func drawClassicPen(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 11, y: 44, width: 22, height: size.height - 40)

        // Smooth tapered dark-metallic nose cone
        let cone = UIBezierPath()
        cone.move(to: CGPoint(x: midX - 11, y: 46))
        cone.addQuadCurve(to: CGPoint(x: midX - 3.0, y: 17), controlPoint: CGPoint(x: midX - 7.5, y: 28))
        cone.addLine(to: CGPoint(x: midX + 3.0, y: 17))
        cone.addQuadCurve(to: CGPoint(x: midX + 11, y: 46), controlPoint: CGPoint(x: midX + 7.5, y: 28))
        cone.close()

        fillLinearGradient(
            in: cg,
            path: cone.cgPath,
            colors: [
                UIColor(white: 0.22, alpha: 1),
                UIColor(white: 0.44, alpha: 1),
                UIColor(white: 0.26, alpha: 1),
                UIColor(white: 0.14, alpha: 1)
            ],
            locations: [0.0, 0.34, 0.72, 1.0],
            start: CGPoint(x: midX - 11, y: 32),
            end: CGPoint(x: midX + 11, y: 32)
        )

        // Colored ink tip at apex
        let tip = UIBezierPath()
        tip.move(to: CGPoint(x: midX - 3.2, y: 18.5))
        tip.addQuadCurve(to: CGPoint(x: midX, y: 8.5), controlPoint: CGPoint(x: midX - 2.2, y: 11.5))
        tip.addQuadCurve(to: CGPoint(x: midX + 3.2, y: 18.5), controlPoint: CGPoint(x: midX + 2.2, y: 11.5))
        tip.close()
        fillLinearGradient(
            in: cg,
            path: tip.cgPath,
            colors: [shadeColor(color, factor: 0.8), tintHighlight(color, amount: 0.28), shadeColor(color, factor: 0.7)],
            locations: [0.0, 0.4, 1.0],
            start: CGPoint(x: midX - 3.5, y: 14),
            end: CGPoint(x: midX + 3.5, y: 14)
        )

        // Main dark metallic body
        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 2)

        // Prominent colored collar band
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 50, width: barrelRect.width, height: 22), color: color)
    }

    /// Precision Technical Fineliner (.monoline)
    private static func drawMonolinePen(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 10.5, y: 44, width: 21, height: size.height - 40)

        // Stepped precision metal collar
        let shoulder = UIBezierPath()
        shoulder.move(to: CGPoint(x: midX - 10.5, y: 45))
        shoulder.addLine(to: CGPoint(x: midX - 5.2, y: 26))
        shoulder.addLine(to: CGPoint(x: midX + 5.2, y: 26))
        shoulder.addLine(to: CGPoint(x: midX + 10.5, y: 45))
        shoulder.close()
        fillLinearGradient(
            in: cg,
            path: shoulder.cgPath,
            colors: [UIColor(white: 0.28, alpha: 1), UIColor(white: 0.54, alpha: 1), UIColor(white: 0.20, alpha: 1)],
            locations: [0.0, 0.36, 1.0],
            start: CGPoint(x: midX - 10.5, y: 35),
            end: CGPoint(x: midX + 10.5, y: 35)
        )

        // Needle sleeve
        let sleeve = UIBezierPath(roundedRect: CGRect(x: midX - 2.3, y: 16, width: 4.6, height: 11), cornerRadius: 1)
        fillLinearGradient(
            in: cg,
            path: sleeve.cgPath,
            colors: [UIColor(white: 0.45, alpha: 1), UIColor(white: 0.78, alpha: 1), UIColor(white: 0.32, alpha: 1)],
            locations: [0.0, 0.38, 1.0],
            start: CGPoint(x: midX - 2.3, y: 21),
            end: CGPoint(x: midX + 2.3, y: 21)
        )

        // Fine colored tip
        let fineTip = UIBezierPath(roundedRect: CGRect(x: midX - 1.5, y: 8.5, width: 3.0, height: 8.5), cornerRadius: 1.5)
        cg.setFillColor(color.cgColor)
        cg.addPath(fineTip.cgPath)
        cg.fillPath()

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 2)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 49, width: barrelRect.width, height: 13), color: color)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 66, width: barrelRect.width, height: 5), color: color)
    }

    /// Calligraphy Fountain Pen (.fountainPen)
    private static func drawFountainPen(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 11, y: 48, width: 22, height: size.height - 44)

        // Classic flared calligraphy nib
        let nib = UIBezierPath()
        nib.move(to: CGPoint(x: midX, y: 8))
        nib.addLine(to: CGPoint(x: midX + 7.5, y: 26))
        nib.addLine(to: CGPoint(x: midX + 5.0, y: 48))
        nib.addLine(to: CGPoint(x: midX - 5.0, y: 48))
        nib.addLine(to: CGPoint(x: midX - 7.5, y: 26))
        nib.close()

        fillLinearGradient(
            in: cg,
            path: nib.cgPath,
            colors: [
                UIColor(white: 0.48, alpha: 1),
                UIColor(white: 0.82, alpha: 1),
                UIColor(white: 0.52, alpha: 1),
                UIColor(white: 0.30, alpha: 1)
            ],
            locations: [0.0, 0.36, 0.72, 1.0],
            start: CGPoint(x: midX - 7.5, y: 28),
            end: CGPoint(x: midX + 7.5, y: 28)
        )

        // Colored ink slit & breather hole
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(1.5)
        cg.move(to: CGPoint(x: midX, y: 9.5))
        cg.addLine(to: CGPoint(x: midX, y: 28))
        cg.strokePath()
        cg.setFillColor(color.cgColor)
        cg.fillEllipse(in: CGRect(x: midX - 2.3, y: 26.5, width: 4.6, height: 4.6))
        cg.restoreGState()

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 2.5)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 53, width: barrelRect.width, height: 22), color: color)
    }

    /// Chisel-Tip Highlighter (.marker)
    private static func drawHighlighter(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 13, y: 44, width: 26, height: size.height - 40)

        // Tapered collar
        let collar = UIBezierPath()
        collar.move(to: CGPoint(x: midX - 13, y: 45))
        collar.addLine(to: CGPoint(x: midX - 9, y: 27))
        collar.addLine(to: CGPoint(x: midX + 9, y: 27))
        collar.addLine(to: CGPoint(x: midX + 13, y: 45))
        collar.close()
        fillLinearGradient(
            in: cg,
            path: collar.cgPath,
            colors: [UIColor(white: 0.18, alpha: 1), UIColor(white: 0.34, alpha: 1), UIColor(white: 0.12, alpha: 1)],
            locations: [0.0, 0.35, 1.0],
            start: CGPoint(x: midX - 13, y: 36),
            end: CGPoint(x: midX + 13, y: 36)
        )

        // Angled chisel felt tip in bright highlighter color
        let felt = UIBezierPath()
        felt.move(to: CGPoint(x: midX - 6.8, y: 28))
        felt.addLine(to: CGPoint(x: midX - 6.8, y: 14.5))
        felt.addLine(to: CGPoint(x: midX + 6.8, y: 9.5))
        felt.addLine(to: CGPoint(x: midX + 6.8, y: 28))
        felt.close()
        fillLinearGradient(
            in: cg,
            path: felt.cgPath,
            colors: [shadeColor(color, factor: 0.82), tintHighlight(color, amount: 0.25), shadeColor(color, factor: 0.72)],
            locations: [0.0, 0.42, 1.0],
            start: CGPoint(x: midX - 7, y: 18),
            end: CGPoint(x: midX + 7, y: 18)
        )

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 3)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 48, width: barrelRect.width, height: 28), color: color)
    }

    /// Graphite / Colored Pencil (.pencil)
    private static func drawPencil(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 10, y: 46, width: 20, height: size.height - 42)

        // Sharpened warm wood cone
        let wood = UIBezierPath()
        wood.move(to: CGPoint(x: midX - 10, y: 47))
        wood.addLine(to: CGPoint(x: midX, y: 8.5))
        wood.addLine(to: CGPoint(x: midX + 10, y: 47))
        wood.close()
        fillLinearGradient(
            in: cg,
            path: wood.cgPath,
            colors: [
                UIColor(red: 0.76, green: 0.60, blue: 0.42, alpha: 1),
                UIColor(red: 0.90, green: 0.76, blue: 0.58, alpha: 1),
                UIColor(red: 0.62, green: 0.47, blue: 0.32, alpha: 1)
            ],
            locations: [0.0, 0.38, 1.0],
            start: CGPoint(x: midX - 10, y: 30),
            end: CGPoint(x: midX + 10, y: 30)
        )

        // Colored lead tip
        let lead = UIBezierPath()
        lead.move(to: CGPoint(x: midX - 3.6, y: 22))
        lead.addLine(to: CGPoint(x: midX, y: 8.5))
        lead.addLine(to: CGPoint(x: midX + 3.6, y: 22))
        lead.close()
        cg.setFillColor(color.cgColor)
        cg.addPath(lead.cgPath)
        cg.fillPath()

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 1.5)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 46, width: barrelRect.width, height: 24), color: color)
    }

    /// Wax Crayon (.crayon)
    private static func drawCrayon(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 11.5, y: 44, width: 23, height: size.height - 40)

        let waxTip = UIBezierPath()
        waxTip.move(to: CGPoint(x: midX - 10, y: 45))
        waxTip.addLine(to: CGPoint(x: midX - 3.5, y: 10))
        waxTip.addQuadCurve(to: CGPoint(x: midX + 3.5, y: 10), controlPoint: CGPoint(x: midX, y: 7.5))
        waxTip.addLine(to: CGPoint(x: midX + 10, y: 45))
        waxTip.close()
        fillLinearGradient(
            in: cg,
            path: waxTip.cgPath,
            colors: [shadeColor(color, factor: 0.72), tintHighlight(color, amount: 0.22), shadeColor(color, factor: 0.62)],
            locations: [0.0, 0.36, 1.0],
            start: CGPoint(x: midX - 10, y: 28),
            end: CGPoint(x: midX + 10, y: 28)
        )

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 2)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 48, width: barrelRect.width, height: 24), color: color)
    }

    /// Watercolor Brush (.watercolor)
    private static func drawWatercolorBrush(in cg: CGContext, size: CGSize, color: UIColor) {
        let midX = size.width * 0.5
        let barrelRect = CGRect(x: midX - 10.5, y: 52, width: 21, height: size.height - 48)

        // Tapered brush bristles
        let bristles = UIBezierPath()
        bristles.move(to: CGPoint(x: midX, y: 8))
        bristles.addCurve(
            to: CGPoint(x: midX + 7.5, y: 40),
            controlPoint1: CGPoint(x: midX + 6.5, y: 18),
            controlPoint2: CGPoint(x: midX + 9.0, y: 30)
        )
        bristles.addLine(to: CGPoint(x: midX - 7.5, y: 40))
        bristles.addCurve(
            to: CGPoint(x: midX, y: 8),
            controlPoint1: CGPoint(x: midX - 9.0, y: 30),
            controlPoint2: CGPoint(x: midX - 6.5, y: 18)
        )
        bristles.close()
        fillLinearGradient(
            in: cg,
            path: bristles.cgPath,
            colors: [shadeColor(color, factor: 0.70), tintHighlight(color, amount: 0.28), shadeColor(color, factor: 0.60)],
            locations: [0.0, 0.38, 1.0],
            start: CGPoint(x: midX - 8, y: 26),
            end: CGPoint(x: midX + 8, y: 26)
        )

        // Metallic ferrule
        let ferrule = UIBezierPath(roundedRect: CGRect(x: midX - 9.5, y: 39, width: 19, height: 14), cornerRadius: 1.5)
        fillLinearGradient(
            in: cg,
            path: ferrule.cgPath,
            colors: [UIColor(white: 0.42, alpha: 1), UIColor(white: 0.78, alpha: 1), UIColor(white: 0.30, alpha: 1)],
            locations: [0.0, 0.38, 1.0],
            start: CGPoint(x: midX - 9.5, y: 46),
            end: CGPoint(x: midX + 9.5, y: 46)
        )

        drawMetallicBarrel(in: cg, rect: barrelRect, cornerRadius: 2.5)
        drawColorBand(in: cg, rect: CGRect(x: barrelRect.minX, y: 56, width: barrelRect.width, height: 18), color: color)
    }
}
