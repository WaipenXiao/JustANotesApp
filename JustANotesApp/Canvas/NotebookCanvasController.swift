import Observation
import PencilKit
import UIKit

struct CropRequest: Identifiable, Equatable {
    let id = UUID()
    let notebookID: UUID
    let pageID: UUID
    let item: CanvasImageItem
}

@Observable
final class CanvasCommandBus {
    weak var activeController: NotebookCanvasController?
    var canUndo: Bool = false
    var canRedo: Bool = false
    var zoomPercentage: Int = 100
    var isSnappedToWidth: Bool = true
    var currentPageIndex: Int = 1
    var totalPages: Int = 1

    /// Non-nil when user squeezes Apple Pencil Pro; shows Liquid Glass radial/compact palette at hover location.
    var squeezePaletteLocation: CGPoint?
    /// Non-nil when user taps Crop on a photo.
    var cropRequest: CropRequest?

    func undo() {
        activeController?.performUndo()
    }

    func redo() {
        activeController?.performRedo()
    }

    func snapToFitWidth() {
        activeController?.snapToFitWidth(animated: true)
    }

    func insertImage(_ image: UIImage) {
        activeController?.insertImageInVisibleArea(image)
    }

    func addPage() {
        activeController?.addPage()
    }

    func applyCrop(_ normalizedRect: CGRect, for request: CropRequest) {
        activeController?.applyCrop(normalizedRect, for: request)
        cropRequest = nil
    }
}

final class NotebookCanvasController: UIViewController, UIScrollViewDelegate, UIPencilInteractionDelegate, PageContainerViewDelegate {
    private(set) var notebookID: UUID
    private let store: LibraryStore
    private let toolState: ToolState
    private let commandBus: CanvasCommandBus

    private let scrollView = UIScrollView()
    private let contentContainer = UIView()
    private var pageViews: [PageContainerView] = []
    private var pageNumberLabels: [UILabel] = []
    private let addPageButton = UIButton(type: .system)

    private weak var activePageView: PageContainerView?
    private let snapHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var hasFiredSnapZoneHaptic = false
    private var isCurrentlySnappedToWidth = true
    private var hasPerformedInitialFit = false
    private var lastViewportWidth: CGFloat = 0
    private var lastSyncedRevision: Int = -1

    private let pageGap: CGFloat = 24
    private let verticalMargin: CGFloat = 32
    private let addButtonHeight: CGFloat = 48

    init(
        notebookID: UUID,
        store: LibraryStore,
        toolState: ToolState,
        commandBus: CanvasCommandBus
    ) {
        self.notebookID = notebookID
        self.store = store
        self.toolState = toolState
        self.commandBus = commandBus
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var notebook: Notebook? {
        store.notebook(by: notebookID)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = true
        scrollView.showsHorizontalScrollIndicator = true
        scrollView.alwaysBounceVertical = true
        scrollView.alwaysBounceHorizontal = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .normal
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        scrollView.addSubview(contentContainer)

        setupAddPageButton()
        setupPencilProInteraction()

        // Two-finger double tap or three-finger tap? Let's keep standard UIKit gestures clean;
        // add a double-tap-with-two-fingers to snap right back to exact fit-to-width.
        let snapTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
        snapTap.numberOfTapsRequired = 2
        snapTap.numberOfTouchesRequired = 2
        scrollView.addGestureRecognizer(snapTap)

        rebuildPages()
        syncToolState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        commandBus.activeController = self
        refreshCommandBusState()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let viewportWidth = scrollView.bounds.width
        guard viewportWidth > 10 else { return }

        let viewportChanged = abs(viewportWidth - lastViewportWidth) > 1.0
        if !hasPerformedInitialFit {
            lastViewportWidth = viewportWidth
            updateZoomBounds()
            snapToFitWidth(animated: false, triggerHaptic: false)
            hasPerformedInitialFit = true
        } else if viewportChanged {
            lastViewportWidth = viewportWidth
            let wasSnapped = isCurrentlySnappedToWidth
            updateZoomBounds()
            if wasSnapped {
                snapToFitWidth(animated: false, triggerHaptic: false)
            } else {
                centerContentIfNeeded()
            }
        } else {
            centerContentIfNeeded()
        }
    }

    // MARK: - Setup Helpers

    private func setupAddPageButton() {
        var config = UIButton.Configuration.tinted()
        config.title = "Añadir página"
        config.image = UIImage(systemName: "plus.circle.fill")
        config.imagePadding = 8
        config.cornerStyle = .capsule
        config.baseBackgroundColor = UIColor.white.withAlphaComponent(0.12)
        config.baseForegroundColor = UIColor.white.withAlphaComponent(0.85)
        addPageButton.configuration = config
        addPageButton.addTarget(self, action: #selector(onAddPageTapped), for: .touchUpInside)
        contentContainer.addSubview(addPageButton)
    }

    private func setupPencilProInteraction() {
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)
    }

    // MARK: - External Sync from SwiftUI

    func syncFromSwiftUI(notebookID: UUID, revision: Int, isActive: Bool) {
        if isActive {
            commandBus.activeController = self
        }
        if self.notebookID != notebookID {
            self.notebookID = notebookID
            hasPerformedInitialFit = false
            lastSyncedRevision = revision
            rebuildPages()
            syncToolState()
            if scrollView.bounds.width > 10 {
                updateZoomBounds()
                snapToFitWidth(animated: false, triggerHaptic: false)
                hasPerformedInitialFit = true
            }
            if isActive {
                refreshCommandBusState()
            }
            return
        }

        if lastSyncedRevision != revision {
            lastSyncedRevision = revision
            rebuildPagesPreservingScroll()
        }
        syncToolState()
        if isActive {
            refreshCommandBusState()
        }
    }

    func syncToolState() {
        if let nb = notebook {
            toolState.adaptColorIfNeeded(forBackgroundIsDark: nb.paperConfig.isDarkBackground)
        }
        for pv in pageViews {
            pv.applyToolState(toolState)
        }
    }

    // MARK: - Page Construction & Layout

    private func updateBackdropColor(for config: PaperConfig) {
        if config.isDarkBackground {
            // Pure OLED surround when paper is pure OLED black, subtle charcoal otherwise
            view.backgroundColor = config.backgroundColorHex.uppercased() == "#000000"
                ? .black
                : UIColor(white: 0.05, alpha: 1.0)
        } else {
            view.backgroundColor = UIColor(white: 0.14, alpha: 1.0)
        }
    }

    private func rebuildPagesPreservingScroll() {
        let savedOffset = scrollView.contentOffset
        let savedZoom = scrollView.zoomScale
        rebuildPages()
        updateZoomBounds()
        let clampedZoom = max(scrollView.minimumZoomScale, min(scrollView.maximumZoomScale, savedZoom))
        scrollView.zoomScale = clampedZoom
        centerContentIfNeeded()
        scrollView.contentOffset = savedOffset
    }

    private func rebuildPages() {
        guard let nb = notebook else { return }
        updateBackdropColor(for: nb.paperConfig)

        // Reuse existing PageContainerViews where possible to keep Undo history intact
        var existingByID: [UUID: PageContainerView] = [:]
        for pv in pageViews {
            existingByID[pv.pageID] = pv
            pv.removeFromSuperview()
        }
        for lbl in pageNumberLabels {
            lbl.removeFromSuperview()
        }
        pageViews.removeAll()
        pageNumberLabels.removeAll()

        let isPaginated = nb.paperConfig.layoutMode == .paginated
        let paperWidth = nb.paperConfig.paperSize.pointSize.width
        var yCursor: CGFloat = isPaginated ? verticalMargin : 0

        for (index, pageMeta) in nb.pages.enumerated() {
            let pageView: PageContainerView
            if let reused = existingByID[pageMeta.id] {
                reused.updatePaperConfig(nb.paperConfig)
                reused.syncImages(pageMeta.images)
                pageView = reused
            } else {
                pageView = PageContainerView(
                    notebookID: nb.id,
                    page: pageMeta,
                    paperConfig: nb.paperConfig,
                    store: store
                )
                pageView.delegate = self
            }

            pageView.frame = CGRect(x: 0, y: yCursor, width: paperWidth, height: pageMeta.height)
            pageView.applyToolState(toolState)
            contentContainer.addSubview(pageView)
            pageViews.append(pageView)

            yCursor += pageMeta.height

            if isPaginated {
                let label = UILabel()
                label.text = "\(index + 1) / \(nb.pages.count)"
                label.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                label.textColor = UIColor.white.withAlphaComponent(0.45)
                label.textAlignment = .center
                label.frame = CGRect(x: 0, y: yCursor + 4, width: paperWidth, height: 16)
                contentContainer.addSubview(label)
                pageNumberLabels.append(label)
                yCursor += pageGap
            }
        }

        if isPaginated {
            addPageButton.isHidden = false
            let btnW: CGFloat = 176
            addPageButton.frame = CGRect(
                x: (paperWidth - btnW) / 2,
                y: yCursor + 8,
                width: btnW,
                height: addButtonHeight
            )
            contentContainer.bringSubviewToFront(addPageButton)
            yCursor += addButtonHeight + verticalMargin + 40
        } else {
            addPageButton.isHidden = true
            yCursor += 60
        }

        contentContainer.frame = CGRect(x: 0, y: 0, width: paperWidth, height: yCursor)
        scrollView.contentSize = CGSize(
            width: paperWidth * scrollView.zoomScale,
            height: yCursor * scrollView.zoomScale
        )

        if activePageView == nil || !pageViews.contains(where: { $0 === activePageView }) {
            activePageView = pageViews.first
        }
        refreshCommandBusState()
    }

    private func layoutInfiniteExpansionIfNeeded(for pageView: PageContainerView, drawingMaxY: CGFloat) {
        guard let nb = notebook,
              nb.paperConfig.layoutMode == .infiniteVertical,
              let firstPage = nb.pages.first,
              firstPage.id == pageView.pageID
        else { return }

        let threshold = firstPage.height - 420
        guard drawingMaxY > threshold else { return }

        let increment = nb.paperConfig.paperSize.pointSize.height
        let newHeight = firstPage.height + increment
        store.expandInfinitePageHeight(notebookID: nb.id, pageID: firstPage.id, newHeight: newHeight)

        let paperWidth = nb.paperConfig.paperSize.pointSize.width
        let savedOffset = scrollView.contentOffset
        pageView.frame = CGRect(x: 0, y: 0, width: paperWidth, height: newHeight)
        let totalHeight = newHeight + 60
        contentContainer.frame = CGRect(x: 0, y: 0, width: paperWidth, height: totalHeight)
        scrollView.contentSize = CGSize(
            width: paperWidth * scrollView.zoomScale,
            height: totalHeight * scrollView.zoomScale
        )
        scrollView.contentOffset = savedOffset
    }

    // MARK: - Magnetic Fit-to-Width Zoom ("Clic")

    private var fitToWidthZoomScale: CGFloat {
        guard let nb = notebook, scrollView.bounds.width > 10 else { return 1.0 }
        let paperWidth = nb.paperConfig.paperSize.pointSize.width
        return max(0.25, scrollView.bounds.width / paperWidth)
    }

    private func updateZoomBounds() {
        let fit = fitToWidthZoomScale
        scrollView.minimumZoomScale = min(0.35, fit * 0.40)
        scrollView.maximumZoomScale = max(5.0, fit * 4.5)
    }

    func snapToFitWidth(animated: Bool, triggerHaptic: Bool = true) {
        let fit = fitToWidthZoomScale
        updateZoomBounds()
        scrollView.setZoomScale(fit, animated: animated)
        isCurrentlySnappedToWidth = true
        centerContentIfNeeded()
        if triggerHaptic {
            snapHaptic.impactOccurred(intensity: 0.65)
        }
        refreshCommandBusState()
    }

    private func centerContentIfNeeded() {
        let boundsSize = scrollView.bounds.size
        let contentW = contentContainer.frame.width
        let contentH = contentContainer.frame.height
        let horizontalInset = max(0, (boundsSize.width - contentW) * 0.5)
        let verticalInset = max(0, (boundsSize.height - contentH) * 0.5)
        scrollView.contentInset = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: max(verticalInset, 100),
            right: horizontalInset
        )
    }

    @objc private func handleTwoFingerDoubleTap() {
        snapToFitWidth(animated: true, triggerHaptic: true)
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        contentContainer
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        snapHaptic.prepare()
        hasFiredSnapZoneHaptic = false
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContentIfNeeded()
        let fit = fitToWidthZoomScale
        let relativeDiff = abs(scrollView.zoomScale - fit) / max(0.001, fit)

        if relativeDiff < 0.03 {
            if !hasFiredSnapZoneHaptic {
                snapHaptic.impactOccurred(intensity: 0.55)
                hasFiredSnapZoneHaptic = true
            }
            isCurrentlySnappedToWidth = true
        } else {
            if relativeDiff > 0.08 {
                hasFiredSnapZoneHaptic = false
            }
            isCurrentlySnappedToWidth = false
        }

        refreshCommandBusState()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        let fit = fitToWidthZoomScale
        let relativeDiff = abs(scale - fit) / max(0.001, fit)
        // Magnetic detent: if within ±6.5% of exact iPad screen width, click right onto exact fit-to-width!
        if relativeDiff <= 0.065 {
            scrollView.setZoomScale(fit, animated: true)
            isCurrentlySnappedToWidth = true
            if !hasFiredSnapZoneHaptic {
                snapHaptic.impactOccurred(intensity: 0.7)
            }
        } else {
            isCurrentlySnappedToWidth = false
        }
        centerContentIfNeeded()
        refreshCommandBusState()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateCurrentVisiblePage()
    }

    private func updateCurrentVisiblePage() {
        guard !pageViews.isEmpty else { return }
        let visibleMidY = (scrollView.contentOffset.y + scrollView.bounds.height * 0.4) / max(0.01, scrollView.zoomScale)
        for (idx, pv) in pageViews.enumerated() {
            if pv.frame.minY <= visibleMidY && visibleMidY <= pv.frame.maxY + pageGap {
                if commandBus.currentPageIndex != idx + 1 {
                    commandBus.currentPageIndex = idx + 1
                }
                return
            }
        }
    }

    // MARK: - Apple Pencil Pro Interactions (Squeeze & Double Tap)

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        switch squeeze.phase {
        case .ended:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if let pose = squeeze.hoverPose {
                commandBus.squeezePaletteLocation = pose.location
            } else {
                commandBus.squeezePaletteLocation = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            }
        case .cancelled:
            commandBus.squeezePaletteLocation = nil
        default:
            break
        }
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser:
            toolState.toggleEraser()
        case .switchPrevious:
            toolState.toggleEraser()
        case .showColorPalette:
            if let pose = tap.hoverPose {
                commandBus.squeezePaletteLocation = pose.location
            } else {
                commandBus.squeezePaletteLocation = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            }
        default:
            toolState.toggleEraser()
        }
        syncToolState()
    }

    // MARK: - Actions (Undo, Redo, Insert Photo, Add Page, Crop)

    func performUndo() {
        guard let page = activePageView ?? pageViews.first else { return }
        page.canvasView.undoManager?.undo()
        store.saveDrawing(page.canvasView.drawing, notebookID: notebookID, pageID: page.pageID)
        refreshCommandBusState()
    }

    func performRedo() {
        guard let page = activePageView ?? pageViews.first else { return }
        page.canvasView.undoManager?.redo()
        store.saveDrawing(page.canvasView.drawing, notebookID: notebookID, pageID: page.pageID)
        refreshCommandBusState()
    }

    func insertImageInVisibleArea(_ image: UIImage) {
        guard let targetPage = visiblePageForInsertion() ?? pageViews.first else { return }
        let visibleCenterInScroll = CGPoint(
            x: scrollView.contentOffset.x + scrollView.bounds.width * 0.5,
            y: scrollView.contentOffset.y + scrollView.bounds.height * 0.45
        )
        let pointInPage = scrollView.convert(visibleCenterInScroll, to: targetPage)
        let clampedPoint = CGPoint(
            x: max(80, min(targetPage.bounds.width - 80, pointInPage.x)),
            y: max(80, min(targetPage.bounds.height - 80, pointInPage.y))
        )
        // Automatically turn off draw-over-photo lock briefly? Keep user's explicit mode,
        // or switch to photo-manipulation mode so user can immediately position/resize their newly inserted photo!
        toolState.drawOverPhotosMode = false
        syncToolState()
        targetPage.insertImage(image, centeredAt: clampedPoint)
        layoutInfiniteExpansionIfNeeded(for: targetPage, drawingMaxY: clampedPoint.y + 220)
    }

    private func visiblePageForInsertion() -> PageContainerView? {
        let visibleMidY = (scrollView.contentOffset.y + scrollView.bounds.height * 0.45) / max(0.01, scrollView.zoomScale)
        if let hit = pageViews.first(where: { $0.frame.minY <= visibleMidY && visibleMidY <= $0.frame.maxY + pageGap }) {
            return hit
        }
        return activePageView ?? pageViews.first
    }

    @objc private func onAddPageTapped() {
        addPage()
    }

    func addPage() {
        guard let nb = notebook, nb.paperConfig.layoutMode == .paginated else { return }
        store.appendPage(to: nb.id)
        rebuildPagesPreservingScroll()
        if let lastPage = pageViews.last {
            activePageView = lastPage
            let targetY = max(0, lastPage.frame.minY * scrollView.zoomScale - 24)
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: targetY), animated: true)
        }
    }

    func applyCrop(_ normalizedRect: CGRect, for request: CropRequest) {
        guard request.notebookID == notebookID,
              let pv = pageViews.first(where: { $0.pageID == request.pageID })
        else { return }
        var updated = pv.images
        if let idx = updated.firstIndex(where: { $0.id == request.item.id }) {
            let oldCrop = updated[idx].normalizedCropRect
            let oldFrame = updated[idx].frame
            // Adjust displayed aspect ratio smoothly to match the newly cropped area
            let widthRatio = normalizedRect.width / max(0.01, oldCrop.width)
            let heightRatio = normalizedRect.height / max(0.01, oldCrop.height)
            updated[idx].normalizedCropRect = normalizedRect
            updated[idx].width = max(48, oldFrame.width * widthRatio)
            updated[idx].height = max(48, oldFrame.height * heightRatio)
            pv.syncImages(updated)
            store.updatePageImages(updated, notebookID: notebookID, pageID: request.pageID)
        }
    }

    private func refreshCommandBusState() {
        let target = activePageView ?? pageViews.first
        commandBus.canUndo = target?.canvasView.undoManager?.canUndo ?? false
        commandBus.canRedo = target?.canvasView.undoManager?.canRedo ?? false

        let fit = fitToWidthZoomScale
        let pct = Int(round((scrollView.zoomScale / max(0.001, fit)) * 100))
        commandBus.zoomPercentage = max(10, pct)
        commandBus.isSnappedToWidth = isCurrentlySnappedToWidth
        commandBus.totalPages = pageViews.count
    }

    // MARK: - PageContainerViewDelegate

    func pageContainerDidBecomeActive(_ pageView: PageContainerView) {
        activePageView = pageView
        refreshCommandBusState()
    }

    func pageContainerDidChangeDrawing(_ pageView: PageContainerView, drawing: PKDrawing) {
        store.saveDrawing(drawing, notebookID: notebookID, pageID: pageView.pageID)
        if !drawing.bounds.isEmpty {
            layoutInfiniteExpansionIfNeeded(for: pageView, drawingMaxY: drawing.bounds.maxY)
        }
        refreshCommandBusState()
    }

    func pageContainerDidEndUsingTool(_ pageView: PageContainerView) {
        // Auto-return eraser: as soon as user lifts Apple Pencil, restore previous writing tool!
        if toolState.activeTool == .eraser && toolState.eraserAutoReturn {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                guard let self else { return }
                self.toolState.handleEraserStrokeFinished()
                self.syncToolState()
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            }
        }
        refreshCommandBusState()
    }

    func pageContainerDidUpdateImages(_ pageView: PageContainerView, images: [CanvasImageItem]) {
        store.updatePageImages(images, notebookID: notebookID, pageID: pageView.pageID)
        if let maxY = images.map({ $0.frame.maxY }).max() {
            layoutInfiniteExpansionIfNeeded(for: pageView, drawingMaxY: maxY)
        }
    }

    func pageContainerDidRequestCrop(_ pageView: PageContainerView, item: CanvasImageItem) {
        commandBus.cropRequest = CropRequest(notebookID: notebookID, pageID: pageView.pageID, item: item)
    }
}
