import UIKit

final class RuledPaperView: UIView {
    var paperConfig: PaperConfig {
        didSet {
            if oldValue != paperConfig {
                setNeedsDisplay()
            }
        }
    }

    init(paperConfig: PaperConfig) {
        self.paperConfig = paperConfig
        super.init(frame: .zero)
        self.contentMode = .redraw
        self.isOpaque = true
        self.isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        cg.setFillColor(paperConfig.backgroundUIColor.cgColor)
        cg.fill(rect)

        if paperConfig.ruledLines.enabled {
            PDFExporter.drawRuledLines(in: cg, rect: bounds, config: paperConfig.ruledLines)
        }
    }
}
