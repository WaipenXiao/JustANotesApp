import PencilKit
import UIKit

protocol PageContainerViewDelegate: AnyObject {
    func pageContainerDidChangeDrawing(_ pageView: PageContainerView, drawing: PKDrawing)
    func pageContainerDidEndUsingTool(_ pageView: PageContainerView)
    func pageContainerDidUpdateImages(_ pageView: PageContainerView, images: [CanvasImageItem])
    func pageContainerDidRequestCrop(_ pageView: PageContainerView, item: CanvasImageItem)
    func pageContainerDidBecomeActive(_ pageView: PageContainerView)
}

final class PageContainerView: UIView, PKCanvasViewDelegate, InteractivePhotoViewDelegate, UnifiedLassoOverlayDelegate {
    let pageID: UUID
    let notebookID: UUID
    let store: LibraryStore
    weak var delegate: PageContainerViewDelegate?

    let paperView: RuledPaperView
    let photosContainer = UIView()
    let canvasView = PKCanvasView()
    let lassoOverlay = UnifiedLassoOverlayView()

    private(set) var images: [CanvasImageItem] = []
    private var photoViews: [UUID: InteractivePhotoView] = [:]
    private var selectedPhotoID: UUID?

    private var drawOverPhotosMode: Bool = true
    private var isLassoMode: Bool = false

    // Active unified lasso snapshot for live preview transforms
    private var lassoSelectedStrokeIndices: [Int] = []
    private var lassoOriginalStrokes: [PKStroke] = []
    private var lassoSelectedImageIDs: [UUID] = []
    private var lassoOriginalImages: [UUID: CGRect] = [:]

    private var isApplyingProgrammaticDrawing = false

    init(
        notebookID: UUID,
        page: NotePageMetadata,
        paperConfig: PaperConfig,
        store: LibraryStore
    ) {
        self.pageID = page.id
        self.notebookID = notebookID
        self.store = store
        self.paperView = RuledPaperView(paperConfig: paperConfig)
        self.images = page.images
        super.init(frame: .zero)

        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = paperConfig.isDarkBackground ? 0.55 : 0.16
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        // Layer 0: Paper background + ruled lines
        paperView.layer.cornerRadius = 4
        paperView.clipsToBounds = true
        addSubview(paperView)

        // Layer 1: Photos (sit beneath ink so user can draw right on top of photos!)
        photosContainer.backgroundColor = .clear
        photosContainer.clipsToBounds = true
        addSubview(photosContainer)

        // Layer 2: PencilKit Canvas (transparent, .light override so OLED white/neon ink never inverts!)
        canvasView.isOpaque = false
        canvasView.backgroundColor = .clear
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.isScrollEnabled = false
        canvasView.bounces = false
        canvasView.delegate = self
        canvasView.drawingPolicy = .pencilOnly
        addSubview(canvasView)

        // Layer 3: Unified freeform lasso overlay (active only when lasso tool is selected)
        lassoOverlay.isHidden = true
        lassoOverlay.delegate = self
        addSubview(lassoOverlay)

        // Load persisted drawing & photos
        isApplyingProgrammaticDrawing = true
        canvasView.drawing = store.loadDrawing(notebookID: notebookID, pageID: pageID)
        isApplyingProgrammaticDrawing = false

        rebuildPhotoViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        paperView.frame = bounds
        photosContainer.frame = bounds
        canvasView.frame = bounds
        lassoOverlay.frame = bounds
    }

    /// Smart hit-testing:
    /// - Lasso mode -> `lassoOverlay` captures freeform loops & selection transforms.
    /// - Photo-edit mode (`drawOverPhotosMode == false`) -> touches over any photo or its handles/bar route to `photosContainer`.
    /// - Draw-over-photos mode (`drawOverPhotosMode == true`) -> all touches go straight to `PKCanvasView` so ink draws over photos seamlessly.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.insetBy(dx: -40, dy: -60).contains(point) else { return nil }

        if isLassoMode {
            let lassoPoint = convert(point, to: lassoOverlay)
            return lassoOverlay.hitTest(lassoPoint, with: event) ?? lassoOverlay
        }

        if !drawOverPhotosMode {
            let photosPoint = convert(point, to: photosContainer)
            // Prioritize currently selected photo (for handles & floating action bar)
            if let selectedID = selectedPhotoID, let selView = photoViews[selectedID] {
                let p = photosContainer.convert(photosPoint, to: selView)
                if let hit = selView.hitTest(p, with: event) {
                    return hit
                }
            }
            // Check other photos in reverse z-order
            for subview in photosContainer.subviews.reversed() {
                let p = photosContainer.convert(photosPoint, to: subview)
                if let hit = subview.hitTest(p, with: event) {
                    return hit
                }
            }
            // Tapping empty space deselects photo
            if selectedPhotoID != nil {
                deselectAllPhotos()
            }
        }

        if bounds.contains(point) {
            return canvasView.hitTest(convert(point, to: canvasView), with: event) ?? canvasView
        }
        return nil
    }

    // MARK: - Tool & Paper Sync

    func applyToolState(_ toolState: ToolState) {
        let wasLasso = isLassoMode
        isLassoMode = (toolState.activeTool == .lasso)
        drawOverPhotosMode = toolState.drawOverPhotosMode

        if drawOverPhotosMode || isLassoMode {
            deselectAllPhotos()
        }

        if wasLasso && !isLassoMode {
            lassoOverlay.clearSelection(notifyDelegate: true)
        }
        lassoOverlay.isHidden = !isLassoMode

        canvasView.drawingPolicy = toolState.allowFingerDrawing ? .anyInput : .pencilOnly
        canvasView.tool = toolState.makePKTool()
    }

    func updatePaperConfig(_ config: PaperConfig) {
        paperView.paperConfig = config
        layer.shadowOpacity = config.isDarkBackground ? 0.55 : 0.16
    }

    func syncImages(_ updatedImages: [CanvasImageItem]) {
        self.images = updatedImages
        rebuildPhotoViews()
    }

    func deselectAllPhotos() {
        selectedPhotoID = nil
        for view in photoViews.values {
            view.isSelected = false
        }
    }

    // MARK: - Photo Management

    private func rebuildPhotoViews() {
        let existingIDs = Set(photoViews.keys)
        let incomingIDs = Set(images.map(\.id))

        for removedID in existingIDs.subtracting(incomingIDs) {
            photoViews[removedID]?.removeFromSuperview()
            photoViews.removeValue(forKey: removedID)
        }

        for item in images.sorted(by: { $0.zIndex < $1.zIndex }) {
            let source = store.loadImageAsset(filename: item.filename, notebookID: notebookID)
            if let existing = photoViews[item.id] {
                existing.update(item: item, sourceImage: source)
                photosContainer.bringSubviewToFront(existing)
            } else {
                let view = InteractivePhotoView(item: item, sourceImage: source)
                view.delegate = self
                photosContainer.addSubview(view)
                photoViews[item.id] = view
            }
        }
    }

    func insertImage(_ image: UIImage, centeredAt point: CGPoint) {
        guard let filename = store.saveImageAsset(image, for: notebookID) else { return }
        let maxInitialWidth = min(bounds.width * 0.55, 340)
        let aspect = max(0.2, image.size.width / max(1, image.size.height))
        let width = maxInitialWidth
        let height = width / aspect

        let x = max(16, min(bounds.width - width - 16, point.x - width / 2))
        let y = max(16, min(bounds.height - height - 16, point.y - height / 2))
        let nextZ = (images.map(\.zIndex).max() ?? 0) + 1

        let item = CanvasImageItem(
            filename: filename,
            x: x,
            y: y,
            width: width,
            height: height,
            zIndex: nextZ
        )
        images.append(item)
        rebuildPhotoViews()
        delegate?.pageContainerDidUpdateImages(self, images: images)
        delegate?.pageContainerDidBecomeActive(self)

        if !drawOverPhotosMode, let view = photoViews[item.id] {
            photoViewDidSelect(view)
        }
    }

    // MARK: - InteractivePhotoViewDelegate

    func photoViewDidSelect(_ view: InteractivePhotoView) {
        selectedPhotoID = view.itemID
        for (id, v) in photoViews {
            v.isSelected = (id == view.itemID)
        }
        photosContainer.bringSubviewToFront(view)
        delegate?.pageContainerDidBecomeActive(self)
    }

    func photoViewDidChangeFrame(_ view: InteractivePhotoView, newFrame: CGRect, committed: Bool) {
        guard let idx = images.firstIndex(where: { $0.id == view.itemID }) else { return }
        images[idx].frame = newFrame
        if committed {
            delegate?.pageContainerDidUpdateImages(self, images: images)
        }
    }

    func photoViewDidRequestCrop(_ view: InteractivePhotoView) {
        guard let item = images.first(where: { $0.id == view.itemID }) else { return }
        delegate?.pageContainerDidRequestCrop(self, item: item)
    }

    func photoViewDidRequestDelete(_ view: InteractivePhotoView) {
        images.removeAll { $0.id == view.itemID }
        if selectedPhotoID == view.itemID {
            selectedPhotoID = nil
        }
        rebuildPhotoViews()
        delegate?.pageContainerDidUpdateImages(self, images: images)
    }

    func photoViewDidRequestBringToFront(_ view: InteractivePhotoView) {
        guard let idx = images.firstIndex(where: { $0.id == view.itemID }) else { return }
        let maxZ = (images.map(\.zIndex).max() ?? 0) + 1
        images[idx].zIndex = maxZ
        photosContainer.bringSubviewToFront(view)
        delegate?.pageContainerDidUpdateImages(self, images: images)
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingProgrammaticDrawing else { return }
        delegate?.pageContainerDidBecomeActive(self)
        delegate?.pageContainerDidChangeDrawing(self, drawing: canvasView.drawing)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        delegate?.pageContainerDidEndUsingTool(self)
    }

    // MARK: - UnifiedLassoOverlayDelegate

    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didCompleteLassoPath path: UIBezierPath) -> (strokeIndices: [Int], imageIDs: [UUID], bounds: CGRect)? {
        delegate?.pageContainerDidBecomeActive(self)
        let strokes = canvasView.drawing.strokes
        var matchedStrokeIndices: [Int] = []
        var unionRect = CGRect.null

        for (index, stroke) in strokes.enumerated() {
            let strokeBounds = stroke.renderBounds
            if !path.bounds.intersects(strokeBounds) { continue }

            var insideCount = 0
            var totalSamples = 0
            let step = max(1, stroke.path.count / 16)
            for i in stride(from: 0, to: stroke.path.count, by: step) {
                let pt = stroke.path[i].location.applying(stroke.transform)
                totalSamples += 1
                if path.contains(pt) {
                    insideCount += 1
                }
            }
            let centerInside = path.contains(CGPoint(x: strokeBounds.midX, y: strokeBounds.midY))
            if centerInside || (totalSamples > 0 && Double(insideCount) / Double(totalSamples) >= 0.35) {
                matchedStrokeIndices.append(index)
                unionRect = unionRect.union(strokeBounds)
            }
        }

        var matchedImageIDs: [UUID] = []
        for img in images {
            let frame = img.frame
            if !path.bounds.intersects(frame) { continue }
            let center = CGPoint(x: frame.midX, y: frame.midY)
            let corners = [
                CGPoint(x: frame.minX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.minY),
                CGPoint(x: frame.minX, y: frame.maxY),
                CGPoint(x: frame.maxX, y: frame.maxY)
            ]
            let cornersInside = corners.filter { path.contains($0) }.count
            if path.contains(center) || cornersInside >= 2 {
                matchedImageIDs.append(img.id)
                unionRect = unionRect.union(frame)
            }
        }

        guard !matchedStrokeIndices.isEmpty || !matchedImageIDs.isEmpty else {
            return nil
        }

        lassoSelectedStrokeIndices = matchedStrokeIndices
        lassoOriginalStrokes = strokes
        lassoSelectedImageIDs = matchedImageIDs
        lassoOriginalImages = Dictionary(uniqueKeysWithValues: images.filter { matchedImageIDs.contains($0.id) }.map { ($0.id, $0.frame) })

        return (matchedStrokeIndices, matchedImageIDs, unionRect)
    }

    private func applyUnifiedTransform(translation: CGPoint, scale: CGFloat, anchor: CGPoint, commit: Bool) {
        // Compute affine transform: translate to anchor -> scale -> translate back -> apply translation
        let affine = CGAffineTransform(translationX: -anchor.x, y: -anchor.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: anchor.x + translation.x, y: anchor.y + translation.y))

        if !lassoSelectedStrokeIndices.isEmpty {
            var updatedStrokes = lassoOriginalStrokes
            for idx in lassoSelectedStrokeIndices where idx < updatedStrokes.count {
                var stroke = updatedStrokes[idx]
                stroke.transform = stroke.transform.concatenating(affine)
                updatedStrokes[idx] = stroke
            }
            isApplyingProgrammaticDrawing = true
            canvasView.drawing = PKDrawing(strokes: updatedStrokes)
            isApplyingProgrammaticDrawing = false
            if commit {
                lassoOriginalStrokes = updatedStrokes
                delegate?.pageContainerDidChangeDrawing(self, drawing: canvasView.drawing)
            }
        }

        if !lassoSelectedImageIDs.isEmpty {
            for imgID in lassoSelectedImageIDs {
                guard let origFrame = lassoOriginalImages[imgID],
                      let idx = images.firstIndex(where: { $0.id == imgID })
                else { continue }
                let newOrigin = origFrame.origin.applying(affine)
                let newFrame = CGRect(
                    x: newOrigin.x,
                    y: newOrigin.y,
                    width: max(24, origFrame.width * scale),
                    height: max(24, origFrame.height * scale)
                )
                images[idx].frame = newFrame
                photoViews[imgID]?.frame = newFrame
            }
            if commit {
                lassoOriginalImages = Dictionary(uniqueKeysWithValues: images.filter { lassoSelectedImageIDs.contains($0.id) }.map { ($0.id, $0.frame) })
                delegate?.pageContainerDidUpdateImages(self, images: images)
            }
        }
    }

    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didTransformPreview translation: CGPoint, scale: CGFloat, anchor: CGPoint) {
        applyUnifiedTransform(translation: translation, scale: scale, anchor: anchor, commit: false)
    }

    func lassoOverlay(_ overlay: UnifiedLassoOverlayView, didCommitTransform translation: CGPoint, scale: CGFloat, anchor: CGPoint) {
        applyUnifiedTransform(translation: translation, scale: scale, anchor: anchor, commit: true)
    }

    func lassoOverlayDidRequestDelete(_ overlay: UnifiedLassoOverlayView) {
        if !lassoSelectedStrokeIndices.isEmpty {
            let removeSet = Set(lassoSelectedStrokeIndices)
            let remaining = canvasView.drawing.strokes.enumerated().compactMap { removeSet.contains($0.offset) ? nil : $0.element }
            isApplyingProgrammaticDrawing = true
            canvasView.drawing = PKDrawing(strokes: remaining)
            isApplyingProgrammaticDrawing = false
            delegate?.pageContainerDidChangeDrawing(self, drawing: canvasView.drawing)
        }
        if !lassoSelectedImageIDs.isEmpty {
            let removeIDs = Set(lassoSelectedImageIDs)
            images.removeAll { removeIDs.contains($0.id) }
            rebuildPhotoViews()
            delegate?.pageContainerDidUpdateImages(self, images: images)
        }
        lassoSelectedStrokeIndices.removeAll()
        lassoOriginalStrokes.removeAll()
        lassoSelectedImageIDs.removeAll()
        lassoOriginalImages.removeAll()
    }

    func lassoOverlayDidRequestDuplicate(_ overlay: UnifiedLassoOverlayView) {
        let offset = CGPoint(x: 24, y: 24)
        var newUnion = CGRect.null
        var newStrokeIndices: [Int] = []
        var newImageIDs: [UUID] = []

        if !lassoSelectedStrokeIndices.isEmpty {
            var allStrokes = canvasView.drawing.strokes
            for idx in lassoSelectedStrokeIndices where idx < allStrokes.count {
                var copy = allStrokes[idx]
                copy.transform = copy.transform.concatenating(CGAffineTransform(translationX: offset.x, y: offset.y))
                newStrokeIndices.append(allStrokes.count)
                allStrokes.append(copy)
                newUnion = newUnion.union(copy.renderBounds)
            }
            isApplyingProgrammaticDrawing = true
            canvasView.drawing = PKDrawing(strokes: allStrokes)
            isApplyingProgrammaticDrawing = false
            lassoOriginalStrokes = allStrokes
            delegate?.pageContainerDidChangeDrawing(self, drawing: canvasView.drawing)
        }

        if !lassoSelectedImageIDs.isEmpty {
            var nextZ = (images.map(\.zIndex).max() ?? 0) + 1
            for imgID in lassoSelectedImageIDs {
                guard let orig = images.first(where: { $0.id == imgID }) else { continue }
                var copy = orig
                copy.id = UUID()
                copy.x += offset.x
                copy.y += offset.y
                copy.zIndex = nextZ
                nextZ += 1
                images.append(copy)
                newImageIDs.append(copy.id)
                newUnion = newUnion.union(copy.frame)
            }
            rebuildPhotoViews()
            delegate?.pageContainerDidUpdateImages(self, images: images)
        }

        lassoSelectedStrokeIndices = newStrokeIndices
        lassoSelectedImageIDs = newImageIDs
        lassoOriginalImages = Dictionary(uniqueKeysWithValues: images.filter { newImageIDs.contains($0.id) }.map { ($0.id, $0.frame) })

        if !newUnion.isEmpty {
            overlay.updateSelectionBox(to: newUnion)
        }
    }

    func lassoOverlayDidClearSelection(_ overlay: UnifiedLassoOverlayView) {
        lassoSelectedStrokeIndices.removeAll()
        lassoOriginalStrokes.removeAll()
        lassoSelectedImageIDs.removeAll()
        lassoOriginalImages.removeAll()
    }
}
