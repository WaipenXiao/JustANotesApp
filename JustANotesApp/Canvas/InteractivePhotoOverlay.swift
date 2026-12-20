import UIKit

protocol InteractivePhotoViewDelegate: AnyObject {
    func photoViewDidSelect(_ view: InteractivePhotoView)
    func photoViewDidBeginInteractiveGesture(_ view: InteractivePhotoView)
    func photoViewDidEndInteractiveGesture(_ view: InteractivePhotoView)
    func photoViewDidChangeLogicalFrame(_ view: InteractivePhotoView, newLogicalFrame: CGRect, committed: Bool)
    func photoViewDidRequestCrop(_ view: InteractivePhotoView)
    func photoViewDidRequestDelete(_ view: InteractivePhotoView)
    func photoViewDidRequestBringToFront(_ view: InteractivePhotoView)
}

final class InteractivePhotoView: UIView {
    let itemID: UUID
    private(set) var item: CanvasImageItem
    weak var delegate: InteractivePhotoViewDelegate?

    private var currentZoomScale: CGFloat = 1.0
    private var currentContentOffset: CGPoint = .zero

    private let imageView = UIImageView()
    private let borderLayer = CAShapeLayer()
    private var cornerHandles: [UIView] = []
    private let actionBar = UIStackView()
    private let actionBarBackground = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))

    private var sourceImage: UIImage?
    private var panStartLogicalFrame: CGRect = .zero
    private var resizeStartLogicalFrame: CGRect = .zero
    private var activeResizeCorner: Int = 0

    var isSelected: Bool = false {
        didSet {
            updateSelectionAppearance()
        }
    }

    init(item: CanvasImageItem, sourceImage: UIImage?, zoomScale: CGFloat, contentOffset: CGPoint) {
        self.itemID = item.id
        self.item = item
        self.sourceImage = sourceImage
        self.currentZoomScale = max(0.05, zoomScale)
        self.currentContentOffset = contentOffset
        super.init(frame: .zero)

        clipsToBounds = false
        backgroundColor = .clear

        imageView.contentMode = .scaleToFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 4
        addSubview(imageView)

        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.white.cgColor
        borderLayer.lineWidth = 2
        layer.addSublayer(borderLayer)

        setupHandles()
        setupActionBar()
        setupGestures()
        refreshImage()
        syncViewport(zoomScale: zoomScale, contentOffset: contentOffset)
        updateSelectionAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(item: CanvasImageItem, sourceImage: UIImage?, zoomScale: CGFloat, contentOffset: CGPoint) {
        self.item = item
        if let sourceImage {
            self.sourceImage = sourceImage
        }
        refreshImage()
        syncViewport(zoomScale: zoomScale, contentOffset: contentOffset)
        setNeedsLayout()
    }

    func syncViewport(zoomScale: CGFloat, contentOffset: CGPoint) {
        self.currentZoomScale = max(0.05, zoomScale)
        self.currentContentOffset = contentOffset
        let f = item.frame
        self.frame = CGRect(
            x: f.origin.x * currentZoomScale - contentOffset.x,
            y: f.origin.y * currentZoomScale - contentOffset.y,
            width: f.width * currentZoomScale,
            height: f.height * currentZoomScale
        )
    }

    private func refreshImage() {
        guard let sourceImage else {
            imageView.image = nil
            return
        }
        imageView.image = PDFExporter.croppedImage(sourceImage, normalizedRect: item.normalizedCropRect)
    }

    private func setupHandles() {
        for idx in 0..<4 {
            let handle = UIView()
            handle.tag = idx
            handle.backgroundColor = .white
            handle.layer.borderColor = UIColor.black.withAlphaComponent(0.7).cgColor
            handle.layer.borderWidth = 1.5
            handle.layer.cornerRadius = 10
            handle.layer.shadowColor = UIColor.black.cgColor
            handle.layer.shadowOpacity = 0.35
            handle.layer.shadowRadius = 4
            handle.layer.shadowOffset = .zero

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCornerResize(_:)))
            handle.addGestureRecognizer(pan)
            addSubview(handle)
            cornerHandles.append(handle)
        }
    }

    private func setupActionBar() {
        actionBarBackground.layer.cornerRadius = 17
        actionBarBackground.clipsToBounds = true
        actionBarBackground.layer.borderWidth = 0.5
        actionBarBackground.layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        addSubview(actionBarBackground)

        actionBar.axis = .horizontal
        actionBar.spacing = 6
        actionBar.alignment = .center
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        actionBarBackground.contentView.addSubview(actionBar)

        NSLayoutConstraint.activate([
            actionBar.leadingAnchor.constraint(equalTo: actionBarBackground.contentView.leadingAnchor, constant: 8),
            actionBar.trailingAnchor.constraint(equalTo: actionBarBackground.contentView.trailingAnchor, constant: -8),
            actionBar.topAnchor.constraint(equalTo: actionBarBackground.contentView.topAnchor, constant: 4),
            actionBar.bottomAnchor.constraint(equalTo: actionBarBackground.contentView.bottomAnchor, constant: -4)
        ])

        let cropBtn = makeActionButton(systemName: "crop", tint: .white, action: #selector(onCropTapped))
        let frontBtn = makeActionButton(systemName: "square.3.layers.3d.top.filled", tint: .white, action: #selector(onBringFrontTapped))
        let deleteBtn = makeActionButton(systemName: "trash", tint: .systemRed, action: #selector(onDeleteTapped))

        actionBar.addArrangedSubview(cropBtn)
        actionBar.addArrangedSubview(frontBtn)
        actionBar.addArrangedSubview(deleteBtn)
    }

    private func makeActionButton(systemName: String, tint: UIColor, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        btn.setImage(UIImage(systemName: systemName, withConfiguration: config), for: .normal)
        btn.tintColor = tint
        btn.addTarget(self, action: action, for: .touchUpInside)
        btn.widthAnchor.constraint(equalToConstant: 32).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return btn
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap))
        addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(onDragMove(_:)))
        addGestureRecognizer(pan)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        borderLayer.path = UIBezierPath(roundedRect: bounds, cornerRadius: 4).cgPath

        let handleSize: CGFloat = 20
        let half = handleSize / 2
        let corners: [CGPoint] = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: bounds.width, y: 0),
            CGPoint(x: 0, y: bounds.height),
            CGPoint(x: bounds.width, y: bounds.height)
        ]
        for (i, pt) in corners.enumerated() where i < cornerHandles.count {
            cornerHandles[i].frame = CGRect(x: pt.x - half, y: pt.y - half, width: handleSize, height: handleSize)
        }

        let barWidth: CGFloat = 124
        let barHeight: CGFloat = 38
        actionBarBackground.frame = CGRect(
            x: (bounds.width - barWidth) / 2,
            y: bounds.minY - barHeight - 10,
            width: barWidth,
            height: barHeight
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.insetBy(dx: -14, dy: -14).contains(point) {
            return true
        }
        if isSelected && actionBarBackground.frame.insetBy(dx: -8, dy: -8).contains(point) {
            return true
        }
        return false
    }

    private func updateSelectionAppearance() {
        borderLayer.isHidden = !isSelected
        actionBarBackground.isHidden = !isSelected
        for h in cornerHandles {
            h.isHidden = !isSelected
        }
    }

    @objc private func onTap() {
        delegate?.photoViewDidSelect(self)
    }

    @objc private func onDragMove(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        let z = max(0.05, currentZoomScale)
        let translation = gesture.translation(in: superview)
        switch gesture.state {
        case .began:
            if !isSelected { delegate?.photoViewDidSelect(self) }
            delegate?.photoViewDidBeginInteractiveGesture(self)
            panStartLogicalFrame = item.frame
        case .changed:
            var next = panStartLogicalFrame
            next.origin.x += translation.x / z
            next.origin.y += translation.y / z
            item.frame = next
            syncViewport(zoomScale: currentZoomScale, contentOffset: currentContentOffset)
            delegate?.photoViewDidChangeLogicalFrame(self, newLogicalFrame: next, committed: false)
        case .ended, .cancelled:
            delegate?.photoViewDidChangeLogicalFrame(self, newLogicalFrame: item.frame, committed: true)
            delegate?.photoViewDidEndInteractiveGesture(self)
        default:
            break
        }
    }

    @objc private func handleCornerResize(_ gesture: UIPanGestureRecognizer) {
        guard let superview, let handle = gesture.view else { return }
        let z = max(0.05, currentZoomScale)
        let translation = gesture.translation(in: superview)
        let dx = translation.x / z
        switch gesture.state {
        case .began:
            delegate?.photoViewDidBeginInteractiveGesture(self)
            resizeStartLogicalFrame = item.frame
            activeResizeCorner = handle.tag
        case .changed:
            let aspect = max(0.1, resizeStartLogicalFrame.width / max(1, resizeStartLogicalFrame.height))
            var next = resizeStartLogicalFrame
            let minDim: CGFloat = 48

            switch activeResizeCorner {
            case 3: // Bottom-Right
                let newW = max(minDim, resizeStartLogicalFrame.width + dx)
                next.size = CGSize(width: newW, height: max(minDim, newW / aspect))
            case 2: // Bottom-Left
                let newW = max(minDim, resizeStartLogicalFrame.width - dx)
                next.origin.x = resizeStartLogicalFrame.maxX - newW
                next.size = CGSize(width: newW, height: max(minDim, newW / aspect))
            case 1: // Top-Right
                let newW = max(minDim, resizeStartLogicalFrame.width + dx)
                let newH = max(minDim, newW / aspect)
                next.origin.y = resizeStartLogicalFrame.maxY - newH
                next.size = CGSize(width: newW, height: newH)
            default: // Top-Left
                let newW = max(minDim, resizeStartLogicalFrame.width - dx)
                let newH = max(minDim, newW / aspect)
                next.origin.x = resizeStartLogicalFrame.maxX - newW
                next.origin.y = resizeStartLogicalFrame.maxY - newH
                next.size = CGSize(width: newW, height: newH)
            }

            item.frame = next
            syncViewport(zoomScale: currentZoomScale, contentOffset: currentContentOffset)
            delegate?.photoViewDidChangeLogicalFrame(self, newLogicalFrame: next, committed: false)
        case .ended, .cancelled:
            delegate?.photoViewDidChangeLogicalFrame(self, newLogicalFrame: item.frame, committed: true)
            delegate?.photoViewDidEndInteractiveGesture(self)
        default:
            break
        }
    }

    @objc private func onCropTapped() {
        delegate?.photoViewDidRequestCrop(self)
    }

    @objc private func onBringFrontTapped() {
        delegate?.photoViewDidRequestBringToFront(self)
    }

    @objc private func onDeleteTapped() {
        delegate?.photoViewDidRequestDelete(self)
    }
}
