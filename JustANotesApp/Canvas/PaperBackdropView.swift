import UIKit

/// Renders crisp vector page sheets, distinct page borders/shadows, ruled lines, and page numbers
/// directly at the current `zoomScale` so lines and edges stay razor-sharp at any magnification.
final class PaperBackdropView: UIView {
    var paperConfig: PaperConfig {
        didSet {
            if oldValue != paperConfig { setNeedsDisplay() }
        }
    }
    var pageRects: [CGRect] = [] {
        didSet {
            if oldValue != pageRects { setNeedsDisplay() }
        }
    }
    var currentZoomScale: CGFloat = 1.0 {
        didSet {
            if abs(oldValue - currentZoomScale) > 0.001 { setNeedsDisplay() }
        }
    }

    init(paperConfig: PaperConfig) {
        self.paperConfig = paperConfig
        super.init(frame: .zero)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.contentMode = .redraw
        self.isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        let zoom = max(0.1, currentZoomScale)
        let isDarkPaper = paperConfig.isDarkBackground
        let isPaginated = paperConfig.layoutMode == .paginated

        for (index, logicalRect) in pageRects.enumerated() {
            let scaledRect = CGRect(
                x: logicalRect.origin.x * zoom,
                y: logicalRect.origin.y * zoom,
                width: logicalRect.size.width * zoom,
                height: logicalRect.size.height * zoom
            )
            if !scaledRect.insetBy(dx: -40, dy: -40).intersects(rect) {
                continue
            }

            // Soft drop shadow separating the page cleanly from the desk surface
            cg.saveGState()
            cg.setShadow(
                offset: CGSize(width: 0, height: 4),
                blur: isDarkPaper ? 18 : 14,
                color: UIColor.black.withAlphaComponent(isDarkPaper ? 0.65 : 0.30).cgColor
            )
            let cornerRadius: CGFloat = min(6, 3 * zoom)
            let pagePath = UIBezierPath(roundedRect: scaledRect, cornerRadius: cornerRadius)
            cg.setFillColor(paperConfig.backgroundUIColor.cgColor)
            cg.addPath(pagePath.cgPath)
            cg.fillPath()
            cg.restoreGState()

            // Crisp vector ruled lines clipped inside the page rect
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
                var logicalY = logicalRect.minY + topMargin
                let maxY = logicalRect.maxY - 12
                let leftX = (logicalRect.minX + 20) * zoom
                let rightX = (logicalRect.maxX - 20) * zoom

                while logicalY < maxY {
                    let y = logicalY * zoom
                    cg.move(to: CGPoint(x: leftX, y: y))
                    cg.addLine(to: CGPoint(x: rightX, y: y))
                    logicalY += spacing
                }
                cg.strokePath()
                cg.restoreGState()
            }

            // Crisp subtle border around page so OLED black (#000000) page edges are unmistakable
            cg.saveGState()
            let borderColor = isDarkPaper
                ? UIColor.white.withAlphaComponent(0.18)
                : UIColor.black.withAlphaComponent(0.12)
            cg.setStrokeColor(borderColor.cgColor)
            cg.setLineWidth(1.0)
            cg.addPath(pagePath.cgPath)
            cg.strokePath()
            cg.restoreGState()

            // Subtle page number below each page in paginated mode
            if isPaginated && pageRects.count > 1 {
                let text = "\(index + 1) / \(pageRects.count)" as NSString
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.45)
                ]
                let size = text.size(withAttributes: attrs)
                let labelOrigin = CGPoint(
                    x: scaledRect.midX - size.width / 2,
                    y: scaledRect.maxY + 6
                )
                text.draw(at: labelOrigin, withAttributes: attrs)
            }
        }
    }
}
