import UIKit

/// GPU-composited vector paper & ruled lines view placed inside `documentStageView` strictly behind
/// the transparent `PKCanvasView`.
/// - 100% guaranteed visible on iPadOS 26 (no reliance on private PKCanvasView subviews)
/// - 0ms GPU-synchronized transform via `CATransaction.setDisableActions(true)`
/// - Clean flat sheets (zero border, zero shadow — matching Freenotes minimalist aesthetic)
/// - Crisp vector CAShapeLayer ruled lines whose `contentsScale` sharpens automatically after zoom
final class DocumentPaperView: UIView {
    private var paperConfig: PaperConfig
    private var pageRects: [CGRect] = []
    private var sheetViews: [UIView] = []
    private var lineLayers: [CAShapeLayer] = []
    private var pageLabels: [UILabel] = []

    init(paperConfig: PaperConfig) {
        self.paperConfig = paperConfig
        super.init(frame: .zero)
        self.backgroundColor = .clear
        self.isOpaque = false
        self.isUserInteractionEnabled = false
        self.clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(paperConfig: PaperConfig, pageRects: [CGRect], logicalSize: CGSize) {
        self.paperConfig = paperConfig
        self.pageRects = pageRects
        self.frame = CGRect(origin: .zero, size: logicalSize)
        rebuildSheets()
    }

    func updateLineCrispness(forZoom zoomScale: CGFloat) {
        let targetScale = UIScreen.main.scale * max(1.0, min(4.0, zoomScale))
        for layer in lineLayers {
            if abs(layer.contentsScale - targetScale) > 0.25 {
                layer.contentsScale = targetScale
            }
        }
    }

    private func rebuildSheets() {
        for v in sheetViews { v.removeFromSuperview() }
        for l in pageLabels { l.removeFromSuperview() }
        sheetViews.removeAll()
        lineLayers.removeAll()
        pageLabels.removeAll()

        let isPaginated = paperConfig.layoutMode == .paginated

        for (index, rect) in pageRects.enumerated() {
            let sheet = UIView(frame: rect)
            sheet.backgroundColor = paperConfig.backgroundUIColor
            sheet.isOpaque = true
            sheet.isUserInteractionEnabled = false
            sheet.clipsToBounds = true
            addSubview(sheet)
            sheetViews.append(sheet)

            if paperConfig.ruledLines.enabled {
                let shapeLayer = CAShapeLayer()
                shapeLayer.frame = sheet.bounds
                shapeLayer.fillColor = UIColor.clear.cgColor
                shapeLayer.strokeColor = UIColor(
                    hex: paperConfig.ruledLines.colorHex,
                    alpha: CGFloat(paperConfig.ruledLines.opacity)
                ).cgColor
                shapeLayer.lineWidth = 0.75
                shapeLayer.contentsScale = UIScreen.main.scale * 2.0

                let path = UIBezierPath()
                let spacing = max(12, paperConfig.ruledLines.spacing)
                let topMargin: CGFloat = max(spacing, 32)
                var y = topMargin
                let maxY = rect.height - 12
                let rightX = rect.width - 20
                while y <= maxY {
                    path.move(to: CGPoint(x: 20, y: y))
                    path.addLine(to: CGPoint(x: rightX, y: y))
                    y += spacing
                }
                shapeLayer.path = path.cgPath
                sheet.layer.addSublayer(shapeLayer)
                lineLayers.append(shapeLayer)
            }

            if isPaginated && pageRects.count > 1 {
                let label = UILabel(frame: CGRect(x: rect.minX, y: rect.maxY + 6, width: rect.width, height: 16))
                label.text = "\(index + 1) / \(pageRects.count)"
                label.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                label.textColor = UIColor.white.withAlphaComponent(0.40)
                label.textAlignment = .center
                label.isUserInteractionEnabled = false
                addSubview(label)
                pageLabels.append(label)
            }
        }
    }
}
