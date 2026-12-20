import UIKit

/// Screen-sized sibling backdrop view rendered strictly BEHIND the transparent PKCanvasView.
/// Because its bounds always match the viewport (never a giant 20,000pt bitmap), it uses minimal memory,
/// renders razor-sharp vector ruled lines at any zoom (even 500%), and can NEVER be occluded by PKCanvasView.
final class PaperBackdropView: UIView {
    var paperConfig: PaperConfig = PaperConfig() {
        didSet {
            if oldValue != paperConfig { setNeedsDisplay() }
        }
    }
    /// Logical page rectangles in unzoomed paper coordinate space (origin.x == 0).
    var pageRects: [CGRect] = [] {
        didSet {
            if oldValue != pageRects { setNeedsDisplay() }
        }
    }
    var canvasZoomScale: CGFloat = 1.0 {
        didSet {
            if abs(oldValue - canvasZoomScale) > 0.0001 { setNeedsDisplay() }
        }
    }
    var canvasContentOffset: CGPoint = .zero {
        didSet {
            if abs(oldValue.x - canvasContentOffset.x) > 0.1 || abs(oldValue.y - canvasContentOffset.y) > 0.1 {
                setNeedsDisplay()
            }
        }
    }
    var deskColor: UIColor = UIColor(hex: "#18181A") {
        didSet {
            if oldValue != deskColor { setNeedsDisplay() }
        }
    }

    init(paperConfig: PaperConfig) {
        self.paperConfig = paperConfig
        super.init(frame: .zero)
        self.isOpaque = true
        self.contentMode = .redraw
        self.isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }

        // 1. Fill desk surround outside the paper with clearly distinct dark surface
        cg.setFillColor(deskColor.cgColor)
        cg.fill(rect)

        let zoom = max(0.05, canvasZoomScale)
        let offset = canvasContentOffset
        let isDarkPaper = paperConfig.isDarkBackground
        let isPaginated = paperConfig.layoutMode == .paginated

        for (index, logicalRect) in pageRects.enumerated() {
            // Exact 1:1 coordinate projection from PKCanvasView logical coords -> viewport screen coords
            let screenRect = CGRect(
                x: logicalRect.origin.x * zoom - offset.x,
                y: logicalRect.origin.y * zoom - offset.y,
                width: logicalRect.size.width * zoom,
                height: logicalRect.size.height * zoom
            )

            // Skip off-screen pages for 120Hz performance
            if !screenRect.insetBy(dx: -40, dy: -40).intersects(bounds) {
                continue
            }

            let cornerRadius: CGFloat = min(8, 3.5 * zoom)
            let pagePath = UIBezierPath(roundedRect: screenRect, cornerRadius: cornerRadius)

            // 2. Paper fill + soft elevation shadow
            cg.saveGState()
            cg.setShadow(
                offset: CGSize(width: 0, height: 4),
                blur: isDarkPaper ? 20 : 14,
                color: UIColor.black.withAlphaComponent(isDarkPaper ? 0.72 : 0.32).cgColor
            )
            cg.setFillColor(paperConfig.backgroundUIColor.cgColor)
            cg.addPath(pagePath.cgPath)
            cg.fillPath()
            cg.restoreGState()

            // 3. Crisp vector ruled lines (only draw lines inside visible viewport slice!)
            if paperConfig.ruledLines.enabled {
                cg.saveGState()
                cg.addPath(pagePath.cgPath)
                cg.clip()

                let spacing = max(12, paperConfig.ruledLines.spacing)
                let lineColor = UIColor(
                    hex: paperConfig.ruledLines.colorHex,
                    alpha: CGFloat(paperConfig.ruledLines.opacity)
                )
                cg.setStrokeColor(lineColor.cgColor)
                cg.setLineWidth(max(0.5, 0.75 * zoom))

                let topMargin: CGFloat = max(spacing, 32)
                let firstLogicalY = logicalRect.minY + topMargin
                let maxLogicalY = logicalRect.maxY - 12

                // Only iterate ruled lines visible within the current viewport!
                let visibleMinLogicalY = (bounds.minY + offset.y) / zoom - spacing
                let visibleMaxLogicalY = (bounds.maxY + offset.y) / zoom + spacing

                let startStep = max(0, Int(floor((visibleMinLogicalY - firstLogicalY) / spacing)))
                var logicalY = firstLogicalY + CGFloat(startStep) * spacing
                let stopY = min(maxLogicalY, visibleMaxLogicalY)

                let leftX = (logicalRect.minX + 20) * zoom - offset.x
                let rightX = (logicalRect.maxX - 20) * zoom - offset.x

                while logicalY <= stopY {
                    let y = logicalY * zoom - offset.y
                    cg.move(to: CGPoint(x: leftX, y: y))
                    cg.addLine(to: CGPoint(x: rightX, y: y))
                    logicalY += spacing
                }
                cg.strokePath()
                cg.restoreGState()
            }

            // 4. Clean subtle page edge border so pure OLED black (#000000) sheet boundaries are unmistakable
            cg.saveGState()
            let borderColor = isDarkPaper
                ? UIColor.white.withAlphaComponent(0.20)
                : UIColor.black.withAlphaComponent(0.14)
            cg.setStrokeColor(borderColor.cgColor)
            cg.setLineWidth(1.0)
            cg.addPath(pagePath.cgPath)
            cg.strokePath()
            cg.restoreGState()

            // 5. Subtle page indicator in paginated mode
            if isPaginated && pageRects.count > 1 {
                let text = "\(index + 1) / \(pageRects.count)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.45)
                ]
                let size = text.size(withAttributes: attrs)
                let origin = CGPoint(
                    x: screenRect.midX - size.width / 2,
                    y: screenRect.maxY + 7
                )
                text.draw(at: origin, withAttributes: attrs)
            }
        }
    }
}
