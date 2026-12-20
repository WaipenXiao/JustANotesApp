import SwiftUI
import UIKit

/// Photorealistic, minimalist Apple Notes-style vertical tool illustration rendered in vector CoreGraphics/SwiftUI Canvas.
/// Designed to look 100% native inside iPadOS 26 Liquid Glass bars and curved Squeeze arcs.
struct AppleToolGraphic: View {
    let kind: DockToolKind
    let colorHex: String
    var eraserIsVector: Bool = true
    var compact: Bool = false

    private var accentColor: Color {
        Color(hex: colorHex)
    }

    private var accentUI: UIColor {
        UIColor(hex: colorHex)
    }

    var body: some View {
        Canvas { context, size in
            let midX = size.width * 0.5
            let scaleX = size.width / 28.0
            let scaleY = size.height / 54.0
            let s = min(scaleX, scaleY)

            context.translateBy(x: midX, y: size.height)
            context.scaleBy(x: s, y: s)
            // Coordinate space: x in [-14, +14], y in [-54 (top tip), 0 (bottom edge)]

            switch kind {
            case .pen:
                drawClassicPen(in: &context)
            case .monoline:
                drawMonolinePen(in: &context)
            case .fountainPen:
                drawFountainPen(in: &context)
            case .marker:
                drawHighlighter(in: &context)
            case .pencil:
                drawPencil(in: &context)
            case .crayon:
                drawCrayon(in: &context)
            case .watercolor:
                drawWatercolor(in: &context)
            case .eraser:
                drawEraser(in: &context, isVector: eraserIsVector)
            case .lasso:
                drawLasso(in: &context)
            case .ruler:
                drawRuler(in: &context)
            }
        }
        .frame(width: compact ? 24 : 28, height: compact ? 46 : 54)
    }

    // MARK: - Gradient Helpers

    private var barrelGradient: Gradient {
        Gradient(stops: [
            .init(color: Color(white: 0.16), location: 0.0),
            .init(color: Color(white: 0.34), location: 0.32),
            .init(color: Color(white: 0.22), location: 0.70),
            .init(color: Color(white: 0.10), location: 1.0)
        ])
    }

    private var silverGradient: Gradient {
        Gradient(stops: [
            .init(color: Color(white: 0.44), location: 0.0),
            .init(color: Color(white: 0.84), location: 0.34),
            .init(color: Color(white: 0.56), location: 0.72),
            .init(color: Color(white: 0.30), location: 1.0)
        ])
    }

    private func shadedColorGradient(_ ui: UIColor) -> Gradient {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if !ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            ui.getWhite(&w, alpha: &a)
            r = w; g = w; b = w
        }
        let dark = Color(red: max(0, r * 0.62), green: max(0, g * 0.62), blue: max(0, b * 0.62))
        let mid = Color(red: r, green: g, blue: b)
        let bright = Color(red: min(1, r + (1 - r) * 0.28), green: min(1, g + (1 - g) * 0.28), blue: min(1, b + (1 - b) * 0.28))
        return Gradient(stops: [
            .init(color: dark, location: 0.0),
            .init(color: bright, location: 0.32),
            .init(color: mid, location: 0.68),
            .init(color: dark, location: 1.0)
        ])
    }

    private func fillCylinder(_ path: Path, rect: CGRect, gradient: Gradient, in ctx: inout GraphicsContext) {
        ctx.fill(
            path,
            with: .linearGradient(
                gradient,
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)
            )
        )
    }

    private func drawColorRing(in ctx: inout GraphicsContext, rect: CGRect) {
        let p = Path(rect)
        fillCylinder(p, rect: rect, gradient: shadedColorGradient(accentUI), in: &ctx)
        var lines = Path()
        lines.move(to: CGPoint(x: rect.minX, y: rect.minY))
        lines.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        lines.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        lines.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        ctx.stroke(lines, with: .color(Color.black.opacity(0.35)), lineWidth: 0.7)
    }

    // MARK: - Tool Silhouettes

    /// Apple Classic Pen (.pen)
    private func drawClassicPen(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.5, y: -27, width: 15, height: 29)
        let coneRect = CGRect(x: -7.5, y: -46, width: 15, height: 20)

        var cone = Path()
        cone.move(to: CGPoint(x: -7.5, y: -26.5))
        cone.addQuadCurve(to: CGPoint(x: -2.2, y: -44.5), control: CGPoint(x: -5.4, y: -38))
        cone.addLine(to: CGPoint(x: 2.2, y: -44.5))
        cone.addQuadCurve(to: CGPoint(x: 7.5, y: -26.5), control: CGPoint(x: 5.4, y: -38))
        cone.closeSubpath()
        fillCylinder(cone, rect: coneRect, gradient: barrelGradient, in: &ctx)

        // Colored ink tip
        var tip = Path()
        tip.move(to: CGPoint(x: -2.3, y: -44))
        tip.addQuadCurve(to: CGPoint(x: 0, y: -51.5), control: CGPoint(x: -1.6, y: -49))
        tip.addQuadCurve(to: CGPoint(x: 2.3, y: -44), control: CGPoint(x: 1.6, y: -49))
        tip.closeSubpath()
        fillCylinder(tip, rect: CGRect(x: -2.5, y: -52, width: 5, height: 8), gradient: shadedColorGradient(accentUI), in: &ctx)

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.5)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)

        drawColorRing(in: &ctx, rect: CGRect(x: -7.5, y: -23.5, width: 15, height: 8.5))
    }

    /// Apple Monoline / Precision Fineliner (.monoline)
    private func drawMonolinePen(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.0, y: -26, width: 14, height: 28)

        var shoulder = Path()
        shoulder.move(to: CGPoint(x: -7.0, y: -25.5))
        shoulder.addLine(to: CGPoint(x: -3.5, y: -38.5))
        shoulder.addLine(to: CGPoint(x: 3.5, y: -38.5))
        shoulder.addLine(to: CGPoint(x: 7.0, y: -25.5))
        shoulder.closeSubpath()
        fillCylinder(shoulder, rect: CGRect(x: -7, y: -39, width: 14, height: 14), gradient: silverGradient, in: &ctx)

        let sleeve = CGRect(x: -1.6, y: -45.5, width: 3.2, height: 7.5)
        fillCylinder(Path(roundedRect: sleeve, cornerRadius: 0.6), rect: sleeve, gradient: silverGradient, in: &ctx)

        let nib = CGRect(x: -1.1, y: -51.5, width: 2.2, height: 6.5)
        ctx.fill(Path(roundedRect: nib, cornerRadius: 1.1), with: .color(accentColor))

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.5)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)

        drawColorRing(in: &ctx, rect: CGRect(x: -7.0, y: -23.5, width: 14, height: 5.5))
        drawColorRing(in: &ctx, rect: CGRect(x: -7.0, y: -15.5, width: 14, height: 2.5))
    }

    /// Apple Fountain Pen (.fountainPen)
    private func drawFountainPen(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.5, y: -25, width: 15, height: 27)

        var nib = Path()
        nib.move(to: CGPoint(x: 0, y: -51.5))
        nib.addLine(to: CGPoint(x: 5.4, y: -39))
        nib.addLine(to: CGPoint(x: 3.6, y: -24.5))
        nib.addLine(to: CGPoint(x: -3.6, y: -24.5))
        nib.addLine(to: CGPoint(x: -5.4, y: -39))
        nib.closeSubpath()
        fillCylinder(nib, rect: CGRect(x: -5.5, y: -52, width: 11, height: 28), gradient: silverGradient, in: &ctx)

        // Ink slit + breather hole
        var slit = Path()
        slit.move(to: CGPoint(x: 0, y: -50.5))
        slit.addLine(to: CGPoint(x: 0, y: -37.5))
        ctx.stroke(slit, with: .color(accentColor), lineWidth: 1.2)
        ctx.fill(Path(ellipseIn: CGRect(x: -1.6, y: -38.8, width: 3.2, height: 3.2)), with: .color(accentColor))

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.8)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)
        drawColorRing(in: &ctx, rect: CGRect(x: -7.5, y: -22, width: 15, height: 8.5))
    }

    /// Apple Chisel Highlighter (.marker)
    private func drawHighlighter(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -9.0, y: -27, width: 18, height: 29)

        var collar = Path()
        collar.move(to: CGPoint(x: -9.0, y: -26.5))
        collar.addLine(to: CGPoint(x: -6.2, y: -38.5))
        collar.addLine(to: CGPoint(x: 6.2, y: -38.5))
        collar.addLine(to: CGPoint(x: 9.0, y: -26.5))
        collar.closeSubpath()
        fillCylinder(collar, rect: CGRect(x: -9, y: -39, width: 18, height: 13), gradient: barrelGradient, in: &ctx)

        var felt = Path()
        felt.move(to: CGPoint(x: -4.8, y: -38))
        felt.addLine(to: CGPoint(x: -4.8, y: -47.5))
        felt.addLine(to: CGPoint(x: 4.8, y: -51.0))
        felt.addLine(to: CGPoint(x: 4.8, y: -38))
        felt.closeSubpath()
        fillCylinder(felt, rect: CGRect(x: -5, y: -51, width: 10, height: 13), gradient: shadedColorGradient(accentUI), in: &ctx)

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 2.0)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)
        drawColorRing(in: &ctx, rect: CGRect(x: -9.0, y: -24.5, width: 18, height: 12))
    }

    /// Apple Graphite/Color Pencil (.pencil)
    private func drawPencil(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.0, y: -26, width: 14, height: 28)

        var wood = Path()
        wood.move(to: CGPoint(x: -7.0, y: -25.5))
        wood.addLine(to: CGPoint(x: 0, y: -51.5))
        wood.addLine(to: CGPoint(x: 7.0, y: -25.5))
        wood.closeSubpath()
        let woodGrad = Gradient(stops: [
            .init(color: Color(red: 0.74, green: 0.58, blue: 0.40), location: 0.0),
            .init(color: Color(red: 0.90, green: 0.76, blue: 0.58), location: 0.36),
            .init(color: Color(red: 0.60, green: 0.45, blue: 0.30), location: 1.0)
        ])
        fillCylinder(wood, rect: CGRect(x: -7, y: -52, width: 14, height: 27), gradient: woodGrad, in: &ctx)

        var lead = Path()
        lead.move(to: CGPoint(x: -2.4, y: -42.5))
        lead.addLine(to: CGPoint(x: 0, y: -51.5))
        lead.addLine(to: CGPoint(x: 2.4, y: -42.5))
        lead.closeSubpath()
        ctx.fill(lead, with: .color(accentColor))

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.2)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        drawColorRing(in: &ctx, rect: CGRect(x: -7.0, y: -26, width: 14, height: 10))
    }

    /// Apple Wax Crayon (.crayon)
    private func drawCrayon(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -8.0, y: -28, width: 16, height: 30)

        var wax = Path()
        wax.move(to: CGPoint(x: -6.8, y: -27.5))
        wax.addLine(to: CGPoint(x: -2.6, y: -50))
        wax.addQuadCurve(to: CGPoint(x: 2.6, y: -50), control: CGPoint(x: 0, y: -52))
        wax.addLine(to: CGPoint(x: 6.8, y: -27.5))
        wax.closeSubpath()
        fillCylinder(wax, rect: CGRect(x: -7, y: -52, width: 14, height: 25), gradient: shadedColorGradient(accentUI), in: &ctx)

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.8)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        drawColorRing(in: &ctx, rect: CGRect(x: -8.0, y: -24.5, width: 16, height: 9.5))
    }

    /// Apple Watercolor Brush (.watercolor)
    private func drawWatercolor(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.2, y: -23, width: 14.4, height: 25)

        var bristles = Path()
        bristles.move(to: CGPoint(x: 0, y: -51.5))
        bristles.addCurve(to: CGPoint(x: 5.2, y: -32), control1: CGPoint(x: 4.5, y: -45), control2: CGPoint(x: 6.2, y: -38))
        bristles.addLine(to: CGPoint(x: -5.2, y: -32))
        bristles.addCurve(to: CGPoint(x: 0, y: -51.5), control1: CGPoint(x: -6.2, y: -38), control2: CGPoint(x: -4.5, y: -45))
        bristles.closeSubpath()
        fillCylinder(bristles, rect: CGRect(x: -6, y: -52, width: 12, height: 20), gradient: shadedColorGradient(accentUI), in: &ctx)

        let ferrule = CGRect(x: -6.4, y: -32.5, width: 12.8, height: 10)
        fillCylinder(Path(roundedRect: ferrule, cornerRadius: 1.0), rect: ferrule, gradient: silverGradient, in: &ctx)

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.8)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        drawColorRing(in: &ctx, rect: CGRect(x: -7.2, y: -20, width: 14.4, height: 8))
    }

    /// Iconic Apple Pink-Tip Matte-Black Eraser (.eraser)
    private func drawEraser(in ctx: inout GraphicsContext, isVector: Bool) {
        let pinkTip = CGRect(x: -7.5, y: -48.5, width: 15, height: 15)
        let pinkGrad = Gradient(stops: [
            .init(color: Color(red: 0.80, green: 0.44, blue: 0.46), location: 0.0),
            .init(color: Color(red: 0.98, green: 0.65, blue: 0.67), location: 0.34),
            .init(color: Color(red: 0.92, green: 0.54, blue: 0.56), location: 0.70),
            .init(color: Color(red: 0.72, green: 0.36, blue: 0.39), location: 1.0)
        ])
        fillCylinder(Path(roundedRect: pinkTip, cornerRadius: 3.5), rect: pinkTip, gradient: pinkGrad, in: &ctx)

        let sleeve = CGRect(x: -8.0, y: -36, width: 16, height: 38)
        let sleevePath = Path(roundedRect: sleeve, cornerRadius: 2.0)
        fillCylinder(sleevePath, rect: sleeve, gradient: barrelGradient, in: &ctx)
        ctx.stroke(sleevePath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)

        // Subtle Apple-style × indicator on object/stroke eraser
        if isVector {
            var cross = Path()
            cross.move(to: CGPoint(x: -2.8, y: -28.5))
            cross.addLine(to: CGPoint(x: 2.8, y: -22.9))
            cross.move(to: CGPoint(x: 2.8, y: -28.5))
            cross.addLine(to: CGPoint(x: -2.8, y: -22.9))
            ctx.stroke(cross, with: .color(Color(red: 0.96, green: 0.60, blue: 0.62)), lineWidth: 1.6)
        }
    }

    /// Iconic Apple Diagonal-Striped Lasso (.lasso)
    private func drawLasso(in ctx: inout GraphicsContext) {
        let barrel = CGRect(x: -7.8, y: -26, width: 15.6, height: 28)

        var cone = Path()
        cone.move(to: CGPoint(x: -7.8, y: -25.5))
        cone.addLine(to: CGPoint(x: -3.0, y: -48.5))
        cone.addQuadCurve(to: CGPoint(x: 3.0, y: -48.5), control: CGPoint(x: 0, y: -51.5))
        cone.addLine(to: CGPoint(x: 7.8, y: -25.5))
        cone.closeSubpath()

        fillCylinder(cone, rect: CGRect(x: -8, y: -51, width: 16, height: 26), gradient: barrelGradient, in: &ctx)

        // Crisp silver diagonal barber-pole stripes inside the cone (iconic Apple PencilKit lasso look!)
        ctx.drawLayer { layerCtx in
            layerCtx.clip(to: cone)
            var stripes = Path()
            for yOffset in stride(from: -52.0, through: -22.0, by: 5.5) {
                stripes.move(to: CGPoint(x: -10, y: yOffset + 4))
                stripes.addLine(to: CGPoint(x: 10, y: yOffset - 3))
            }
            layerCtx.stroke(stripes, with: .color(Color.white.opacity(0.65)), lineWidth: 2.0)
        }

        let barrelPath = Path(roundedRect: barrel, cornerRadius: 1.8)
        fillCylinder(barrelPath, rect: barrel, gradient: barrelGradient, in: &ctx)
        ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.14)), lineWidth: 0.6)
    }

    /// Apple Metallic Ruler (.ruler)
    private func drawRuler(in ctx: inout GraphicsContext) {
        let body = CGRect(x: -7.0, y: -48, width: 14, height: 50)
        let bodyPath = Path(roundedRect: body, cornerRadius: 2.0)
        fillCylinder(bodyPath, rect: body, gradient: silverGradient, in: &ctx)
        ctx.stroke(bodyPath, with: .color(Color.white.opacity(0.35)), lineWidth: 0.7)

        var ticks = Path()
        for idx in 0..<11 {
            let y = -44.0 + CGFloat(idx) * 3.8
            let w: CGFloat = (idx % 2 == 0) ? 5.2 : 3.2
            ticks.move(to: CGPoint(x: -7.0, y: y))
            ticks.addLine(to: CGPoint(x: -7.0 + w, y: y))
        }
        ctx.stroke(ticks, with: .color(Color.black.opacity(0.55)), lineWidth: 0.9)
    }
}
