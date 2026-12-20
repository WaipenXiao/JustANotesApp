import PencilKit
import UIKit

protocol UnifiedLassoOverlayDelegate: AnyObject {
    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didCompleteLassoPath path: UIBezierPath) -> (strokeIndices: [Int], imageIDs: [UUID], bounds: CGRect)?
    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didTransformPreview translation: CGPoint, scale: CGFloat, anchor: CGPoint)
    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didCommitTransform translation: CGPoint, scale: CGFloat, anchor: CGPoint)
    func lassoOverlayDidRequestDelete(_ overlay: UnifiedLassoOverlayView)
    func lassoOverlayDidRequestDuplicate(_ overlay: UnifiedLassoOverlayView)
    func lassoOverlayDidClearSelection(_ overlay: UnifiedLassoOverlayView)
}

/// Freeform lasso overlay that selects BOTH PencilKit strokes and CanvasImageItems inside a hand-drawn loop,
/// allowing unified drag-move, corner scaling, duplication, and deletion.
final class UnifiedLassoOverlayView: UIView {
    weak var delegate: UnifiedLassoOverlayDelegate?

    private let lassoShapeLayer = CAShapeLayer()
    private let selectionBoxView = UIView()
    private let resizeHandle = UIView()
    private let actionBarBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let actionBar = UIStackView()

    private var currentPath: UIBezierPath?
    private var pathPoints: [CGPoint] = []
    private var hasSelection: Bool = false
    private var baseSelectionBounds: CGRect = .zero

    private var dragStartPoint: CGPoint = .zero
    private var currentTranslation: CGPoint = .zero
    private var currentScale: CGFloat = 1.0
    private var resizeStartBounds: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false

        // Dashed lasso path
        lassoShapeLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.10).cgColor
        lassoShapeLayer.strokeColor = UIColor.systemBlue.cgColor
        lassoShapeLayer.lineWidth = 2.0
        lassoShapeLayer.lineDashPattern = [6, 4]
        lassoShapeLayer.lineJoin = .round
        lassoShapeLayer.lineCap = .round
        layer.addSublayer(lassoShapeLayer)

        // Selection bounding box
        selectionBoxView.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.06)
        selectionBoxView.layer.borderColor = UIColor.systemBlue.cgColor
        selectionBoxView.layer.borderWidth = 1.75
        selectionBoxView.layer.cornerRadius = 6
        selectionBoxView.isHidden = true
        addSubview(selectionBoxView)

        let movePan = UIPanGestureRecognizer(target: self, action: #selector(handleSelectionMove(_:)))
        selectionBoxView.addGestureRecognizer(movePan)

        // Bottom-right resize handle
        resizeHandle.backgroundColor = .white
        resizeHandle.layer.borderColor = UIColor.systemBlue.cgColor
        resizeHandle.layer.borderWidth = 2.2
        resizeHandle.layer.cornerRadius = 11
        resizeHandle.layer.shadowColor = UIColor.black.cgColor
        resizeHandle.layer.shadowOpacity = 0.3
        resizeHandle.layer.shadowRadius = 4
        resizeHandle.layer.shadowOffset = .zero
        resizeHandle.isHidden = true
        addSubview(resizeHandle)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleSelectionResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)

        // Floating action bar
        actionBarBackground.layer.cornerRadius = 17
        actionBarBackground.clipsToBounds = true
        actionBarBackground.layer.borderWidth = 0.5
        actionBarBackground.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        actionBarBackground.isHidden = true
        addSubview(actionBarBackground)

        actionBar.axis = .horizontal
        actionBar.spacing = 8
        actionBar.alignment = .center
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        actionBarBackground.contentView.addSubview(actionBar)

        NSLayoutConstraint.activate([
            actionBar.leadingAnchor.constraint(equalTo: actionBarBackground.contentView.leadingAnchor, constant: 10),
            actionBar.trailingAnchor.constraint(equalTo: actionBarBackground.contentView.trailingAnchor, constant: -10),
            actionBar.topAnchor.constraint(equalTo: actionBarBackground.contentView.topAnchor, constant: 5),
            actionBar.bottomAnchor.constraint(equalTo: actionBarBackground.contentView.bottomAnchor, constant: -5)
        ])

        let dupBtn = makeButton(title: "Duplicar", systemName: "plus.square.on.square", tint: .white, action: #selector(onDuplicate))
        let delBtn = makeButton(title: "Eliminar", systemName: "trash", tint: .systemRed, action: #selector(onDelete))
        actionBar.addArrangedSubview(dupBtn)
        actionBar.addArrangedSubview(delBtn)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func makeButton(title: String, systemName: String, tint: UIColor, action: Selector) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: systemName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        config.title = title
        config.imagePadding = 5
        config.baseForegroundColor = tint
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            return out
        }
        let btn = UIButton(configuration: config)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    func clearSelection(notifyDelegate: Bool = true) {
        hasSelection = false
        baseSelectionBounds = .zero
        currentTranslation = .zero
        currentScale = 1.0
        lassoShapeLayer.path = nil
        selectionBoxView.isHidden = true
        resizeHandle.isHidden = true
        actionBarBackground.isHidden = true
        if notifyDelegate {
            delegate?.lassoOverlayDidClearSelection(self)
        }
    }

    func updateSelectionBox(to rect: CGRect) {
        let padded = rect.insetBy(dx: -8, dy: -8)
        baseSelectionBounds = padded
        currentTranslation = .zero
        currentScale = 1.0
        hasSelection = true
        layoutSelectionChrome(for: padded)
        selectionBoxView.isHidden = false
        resizeHandle.isHidden = false
        actionBarBackground.isHidden = false
    }

    private func layoutSelectionChrome(for rect: CGRect) {
        selectionBoxView.frame = rect
        let handleSize: CGFloat = 22
        resizeHandle.frame = CGRect(
            x: rect.maxX - handleSize / 2,
            y: rect.maxY - handleSize / 2,
            width: handleSize,
            height: handleSize
        )
        let barW: CGFloat = 196
        let barH: CGFloat = 36
        let clampedX = max(8, min(bounds.width - barW - 8, rect.midX - barW / 2))
        let preferredY = rect.minY - barH - 10
        let barY = preferredY > 8 ? preferredY : min(bounds.height - barH - 8, rect.maxY + 12)
        actionBarBackground.frame = CGRect(x: clampedX, y: barY, width: barW, height: barH)
    }

    // MARK: - Freeform Lasso Touch Tracking

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)

        // If user tapped inside existing selection controls, let gesture recognizers / buttons handle it
        if hasSelection {
            if selectionBoxView.frame.contains(pt) ||
                resizeHandle.frame.insetBy(dx: -12, dy: -12).contains(pt) ||
                actionBarBackground.frame.contains(pt) {
                return
            }
            // Tap outside clears previous selection and begins a fresh lasso
            clearSelection(notifyDelegate: true)
        }

        let path = UIBezierPath()
        path.move(to: pt)
        currentPath = path
        pathPoints = [pt]
        lassoShapeLayer.path = path.cgPath
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let path = currentPath else { return }
        let pt = touch.location(in: self)
        if let last = pathPoints.last, hypot(pt.x - last.x, pt.y - last.y) < 3 {
            return
        }
        path.addLine(to: pt)
        pathPoints.append(pt)
        lassoShapeLayer.path = path.cgPath
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let path = currentPath else { return }
        defer {
            currentPath = nil
            pathPoints.removeAll()
            lassoShapeLayer.path = nil
        }

        guard pathPoints.count >= 4 else { return }
        path.close()

        if let result = delegate?.lassoOverlay(self, didCompleteLassoPath: path),
           (!result.strokeIndices.isEmpty || !result.imageIDs.isEmpty),
           !result.bounds.isEmpty {
            updateSelectionBox(to: result.bounds)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        currentPath = nil
        pathPoints.removeAll()
        lassoShapeLayer.path = nil
    }

    // MARK: - Move & Resize Selection

    @objc private func handleSelectionMove(_ gesture: UIPanGestureRecognizer) {
        guard hasSelection else { return }
        let delta = gesture.translation(in: self)
        switch gesture.state {
        case .began:
            currentTranslation = .zero
        case .changed:
            currentTranslation = delta
            let moved = baseSelectionBounds.offsetBy(dx: delta.x, dy: delta.y)
            layoutSelectionChrome(for: moved)
            delegate?.lassoOverlay(self, didTransformPreview: delta, scale: 1.0, anchor: baseSelectionBounds.origin)
        case .ended, .cancelled:
            let moved = baseSelectionBounds.offsetBy(dx: delta.x, dy: delta.y)
            delegate?.lassoOverlay(self, didCommitTransform: delta, scale: 1.0, anchor: baseSelectionBounds.origin)
            baseSelectionBounds = moved
            currentTranslation = .zero
            layoutSelectionChrome(for: moved)
        default:
            break
        }
    }

    @objc private func handleSelectionResize(_ gesture: UIPanGestureRecognizer) {
        guard hasSelection else { return }
        let delta = gesture.translation(in: self)
        switch gesture.state {
        case .began:
            resizeStartBounds = baseSelectionBounds
            currentScale = 1.0
        case .changed:
            let targetWidth = max(36, resizeStartBounds.width + delta.x)
            let scale = max(0.2, min(5.0, targetWidth / max(1, resizeStartBounds.width)))
            currentScale = scale
            let scaled = CGRect(
                x: resizeStartBounds.origin.x,
                y: resizeStartBounds.origin.y,
                width: resizeStartBounds.width * scale,
                height: resizeStartBounds.height * scale
            )
            layoutSelectionChrome(for: scaled)
            delegate?.lassoOverlay(self, didTransformPreview: .zero, scale: scale, anchor: resizeStartBounds.origin)
        case .ended, .cancelled:
            let scale = currentScale
            let scaled = CGRect(
                x: resizeStartBounds.origin.x,
                y: resizeStartBounds.origin.y,
                width: resizeStartBounds.width * scale,
                height: resizeStartBounds.height * scale
            )
            delegate?.lassoOverlay(self, didCommitTransform: .zero, scale: scale, anchor: resizeStartBounds.origin)
            baseSelectionBounds = scaled
            currentScale = 1.0
            layoutSelectionChrome(for: scaled)
        default:
            break
        }
    }

    @objc private func onDuplicate() {
        delegate?.lassoOverlayDidRequestDuplicate(self)
    }

    @objc private func onDelete() {
        delegate?.lassoOverlayDidRequestDelete(self)
        clearSelection(notifyDelegate: false)
    }
}
