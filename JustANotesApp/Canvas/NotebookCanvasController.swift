import Observation
import PencilKit
import SwiftUI
import UIKit

struct CropRequest: Identifiable, Equatable {
    let id = UUID()
    let notebookID: UUID
    let pageID: UUID
    let item: CanvasImageItem
}

/// Custom PKCanvasView subclass that:
/// 1. Keeps `paperBackdropView` at index 0 and `photosContainerView` at index 1 (always BELOW PencilKit's ink layer).
/// 2. Routes touches to photos when `drawOverPhotosMode == false`, or passes 100% of touches to PencilKit when `drawOverPhotosMode == true`.
final class JustACanvasView: PKCanvasView {
    weak var paperBackdropView: PaperBackdropView?
    weak var photosContainerView: UIView?
    var drawOverPhotosMode: Bool = true
    var onTapEmptyAreaWhileEditingPhotos: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        if let paper = paperBackdropView, paper.superview === self {
            sendSubviewToBack(paper)
            if let photos = photosContainerView, photos.superview === self {
                insertSubview(photos, aboveSubview: paper)
            }
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !drawOverPhotosMode, let photos = photosContainerView {
            let pInPhotos = convert(point, to: photos)
            for sub in photos.subviews.reversed() {
                let pInSub = photos.convert(pInPhotos, to: sub)
                if let hit = sub.hitTest(pInSub, with: event) {
                    return hit
                }
            }
            onTapEmptyAreaWhileEditingPhotos?()
        }
        return super.hitTest(point, with: event)
    }
}

/// Shared observable bridge between the active native PKCanvasView + Apple PKToolPicker and SwiftUI's native Liquid Glass toolbar.
@Observable
final class CanvasCommandBus {
    weak var activeController: NotebookCanvasController?

    // Undo/Redo
    var canUndo: Bool = false
    var canRedo: Bool = false

    // Zoom & pagination status
    var zoomPercentage: Int = 100
    var isSnappedToWidth: Bool = true
    var currentPageIndex: Int = 1
    var totalPages: Int = 1

    // Live reflection of Apple's real PKToolPicker active tool
    var currentToolWidth: CGFloat = 2.4
    var currentToolColorHex: String = "#FFFFFF"
    var currentToolIsInking: Bool = true
    var currentToolSupportsWidth: Bool = true
    var currentToolLabel: String = "Bolígrafo"
    var currentToolWidthRange: ClosedRange<CGFloat> = 0.5...30.0

    // User preferences layered cleanly on top of Apple's PKToolPicker
    var eraserAutoReturn: Bool = false
    var drawOverPhotosMode: Bool = true {
        didSet { activeController?.syncInteractionModes() }
    }
    var allowFingerDrawing: Bool = false {
        didSet { activeController?.syncInteractionModes() }
    }
    var isToolPickerVisible: Bool = true {
        didSet { activeController?.syncToolPickerVisibility() }
    }

    // Active photo crop request
    var cropRequest: CropRequest?

    func undo() {
        activeController?.performUndo()
    }

    func redo() {
        activeController?.performRedo()
    }

    func snapToFitWidth() {
        activeController?.snapToFitWidth(animated: true, triggerHaptic: true)
    }

    func setPreciseToolWidth(_ width: CGFloat) {
        activeController?.applyPreciseToolWidth(width)
    }

    func stepToolWidth(by delta: CGFloat) {
        let next = round((currentToolWidth + delta) * 10) / 10
        let clamped = max(currentToolWidthRange.lowerBound, min(currentToolWidthRange.upperBound, next))
        activeController?.applyPreciseToolWidth(clamped)
    }

    func setToolColor(hex: String) {
        activeController?.applyToolColor(hex: hex)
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

/// Manages a single notebook using Apple's native zooming PKCanvasView (razor-sharp Retina vector rendering at every zoom!)
/// and Apple's genuine PKToolPicker (authentic bottom floating dock + Apple Pencil Pro Squeeze arc!).
final class NotebookCanvasController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, InteractivePhotoViewDelegate {
    private(set) var notebookID: UUID
    private let store: LibraryStore
    private let commandBus: CanvasCommandBus

    private let canvasView = JustACanvasView()
    private let paperBackdropView: PaperBackdropView
    private let photosContainerView = UIView()
    private let toolPicker = PKToolPicker()

    private var photoViews: [UUID: InteractivePhotoView] = [:]
    private var selectedPhotoID: UUID?

    private var isActiveTab: Bool = false
    private var logicalContentSize: CGSize = CGSize(width: 595, height: 842)
    private var pageRects: [CGRect] = []
    private var isApplyingProgrammaticDrawing = false
    private var lastNonEraserTool: PKTool = PKInkingTool(.monoline, color: .white, width: 2.4)

    private let snapHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var hasFiredSnapZoneHaptic = false
    private var isCurrentlySnappedToWidth = true
    private var hasPerformedInitialFit = false
    private var lastViewportWidth: CGFloat = 0
    private var lastSyncedRevision: Int = -1

    // Layout constants in logical paper points
    private let pageHorizontalPadding: CGFloat = 18
    private let pageVerticalPadding: CGFloat = 24
    private let pageGap: CGFloat = 28

    init(notebookID: UUID, store: LibraryStore, commandBus: CanvasCommandBus) {
        self.notebookID = notebookID
        self.store = store
        self.commandBus = commandBus
        let initialConfig = store.notebook(by: notebookID)?.paperConfig ?? PaperConfig()
        self.paperBackdropView = PaperBackdropView(paperConfig: initialConfig)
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

        // Configure native zooming PKCanvasView
        canvasView.delegate = self
        canvasView.isOpaque = true
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = false
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = true
        canvasView.contentInsetAdjustmentBehavior = .automatic
        canvasView.drawingPolicy = commandBus.allowFingerDrawing ? .anyInput : .pencilOnly
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)

        NSLayoutConstraint.activate([
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // Paper backdrop (index 0) + Photos layer (index 1), both strictly UNDERNEATH PencilKit ink
        photosContainerView.backgroundColor = .clear
        photosContainerView.clipsToBounds = false
        canvasView.paperBackdropView = paperBackdropView
        canvasView.photosContainerView = photosContainerView
        canvasView.insertSubview(paperBackdropView, at: 0)
        canvasView.insertSubview(photosContainerView, aboveSubview: paperBackdropView)

        canvasView.onTapEmptyAreaWhileEditingPhotos = { [weak self] in
            self?.deselectAllPhotos()
        }

        // Two-finger double tap snaps right back to exact screen width
        let snapTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
        snapTap.numberOfTapsRequired = 2
        snapTap.numberOfTouchesRequired = 2
        canvasView.addGestureRecognizer(snapTap)

        // Attach Apple's REAL PKToolPicker (dock + Apple Pencil Pro Squeeze arc!)
        toolPicker.addObserver(canvasView)
        toolPicker.addObserver(self)

        loadNotebookContent()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if isActiveTab {
            activateAsFirstResponder()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let viewportW = canvasView.bounds.width
        guard viewportW > 20 else { return }

        let widthChanged = abs(viewportW - lastViewportWidth) > 1.0
        if !hasPerformedInitialFit {
            lastViewportWidth = viewportW
            updateZoomBounds()
            snapToFitWidth(animated: false, triggerHaptic: false)
            hasPerformedInitialFit = true
        } else if widthChanged {
            lastViewportWidth = viewportW
            let wasSnapped = isCurrentlySnappedToWidth
            updateZoomBounds()
            if wasSnapped {
                snapToFitWidth(animated: false, triggerHaptic: false)
            } else {
                updateScaledBackdropAndInsets()
            }
        } else {
            updateScaledBackdropAndInsets()
        }
    }

    // MARK: - SwiftUI Sync

    func syncFromSwiftUI(notebookID: UUID, revision: Int, isActive: Bool) {
        let becameActive = isActive && !isActiveTab
        let becameInactive = !isActive && isActiveTab
        isActiveTab = isActive

        if isActive {
            commandBus.activeController = self
        }

        if self.notebookID != notebookID {
            self.notebookID = notebookID
            hasPerformedInitialFit = false
            lastSyncedRevision = revision
            loadNotebookContent()
            if canvasView.bounds.width > 20 {
                updateZoomBounds()
                snapToFitWidth(animated: false, triggerHaptic: false)
                hasPerformedInitialFit = true
            }
        } else if lastSyncedRevision != revision {
            lastSyncedRevision = revision
            refreshLayoutAndPaperConfig()
        }

        syncInteractionModes()

        if becameActive {
            activateAsFirstResponder()
        } else if becameInactive {
            toolPicker.setVisible(false, forFirstResponder: canvasView)
            canvasView.resignFirstResponder()
        }

        if isActive {
            syncToolMetadataToBus()
            refreshCommandBusState()
        }
    }

    private func activateAsFirstResponder() {
        guard isActiveTab, view.window != nil else { return }
        if let nb = notebook {
            applyInterfaceStyle(for: nb.paperConfig)
        }
        toolPicker.setVisible(commandBus.isToolPickerVisible, forFirstResponder: canvasView)
        if !canvasView.isFirstResponder {
            canvasView.becomeFirstResponder()
        }
        syncToolMetadataToBus()
        refreshCommandBusState()
    }

    func syncToolPickerVisibility() {
        guard isActiveTab else { return }
        toolPicker.setVisible(commandBus.isToolPickerVisible, forFirstResponder: canvasView)
        if commandBus.isToolPickerVisible && !canvasView.isFirstResponder {
            canvasView.becomeFirstResponder()
        }
    }

    func syncInteractionModes() {
        canvasView.drawOverPhotosMode = commandBus.drawOverPhotosMode
        canvasView.drawingPolicy = commandBus.allowFingerDrawing ? .anyInput : .pencilOnly
        if commandBus.drawOverPhotosMode {
            deselectAllPhotos()
        }
    }

    // MARK: - Notebook Loading & Layout

    private func applyInterfaceStyle(for config: PaperConfig) {
        let isDark = config.isDarkBackground
        // Desk surround is clearly distinct from the page so edges are always immediately visible!
        let deskColor: UIColor = isDark
            ? UIColor(hex: "#1C1C1E")
            : UIColor(hex: "#262629")
        view.backgroundColor = deskColor
        canvasView.backgroundColor = deskColor

        let style: UIUserInterfaceStyle = isDark ? .dark : .light
        canvasView.overrideUserInterfaceStyle = style
        toolPicker.colorUserInterfaceStyle = style
    }

    private func loadNotebookContent() {
        guard let nb = notebook else { return }
        applyInterfaceStyle(for: nb.paperConfig)
        computeLogicalLayout(for: nb)

        isApplyingProgrammaticDrawing = true
        if let firstPage = nb.pages.first {
            canvasView.drawing = store.loadDrawing(notebookID: nb.id, pageID: firstPage.id)
        } else {
            canvasView.drawing = PKDrawing()
        }
        isApplyingProgrammaticDrawing = false

        rebuildPhotoViews(for: nb)
        updateZoomBounds()
        updateScaledBackdropAndInsets()
    }

    private func refreshLayoutAndPaperConfig() {
        guard let nb = notebook else { return }
        let savedOffset = canvasView.contentOffset
        let savedZoom = canvasView.zoomScale

        applyInterfaceStyle(for: nb.paperConfig)
        computeLogicalLayout(for: nb)
        rebuildPhotoViews(for: nb)
        updateZoomBounds()

        let clampedZoom = max(canvasView.minimumZoomScale, min(canvasView.maximumZoomScale, savedZoom))
        canvasView.zoomScale = clampedZoom
        updateScaledBackdropAndInsets()
        canvasView.contentOffset = savedOffset
    }

    private func computeLogicalLayout(for nb: Notebook) {
        let paperW = nb.paperConfig.paperSize.pointSize.width
        let isPaginated = nb.paperConfig.layoutMode == .paginated

        var rects: [CGRect] = []
        var yCursor: CGFloat = pageVerticalPadding

        if isPaginated {
            for page in nb.pages {
                let r = CGRect(x: pageHorizontalPadding, y: yCursor, width: paperW, height: page.height)
                rects.append(r)
                yCursor += page.height + pageGap
            }
            yCursor += 90
        } else {
            let h = nb.pages.first?.height ?? (nb.paperConfig.paperSize.pointSize.height * 2.0)
            rects.append(CGRect(x: pageHorizontalPadding, y: pageVerticalPadding, width: paperW, height: h))
            yCursor = pageVerticalPadding + h + 120
        }

        pageRects = rects
        logicalContentSize = CGSize(width: paperW + pageHorizontalPadding * 2, height: yCursor)

        paperBackdropView.paperConfig = nb.paperConfig
        paperBackdropView.pageRects = rects

        // Always set PKCanvasView.contentSize at zoomScale == 1.0 so PencilKit's internal
        // logical coordinate space stays locked 1:1 with logicalContentSize at every zoom level!
        let savedZoom = canvasView.zoomScale
        let savedOffset = canvasView.contentOffset
        if abs(savedZoom - 1.0) > 0.0001 {
            canvasView.zoomScale = 1.0
        }
        canvasView.contentSize = logicalContentSize
        if abs(savedZoom - 1.0) > 0.0001 {
            canvasView.zoomScale = savedZoom
            canvasView.contentOffset = savedOffset
        }
    }

    private func updateScaledBackdropAndInsets() {
        let z = max(0.1, canvasView.zoomScale)
        let scaledSize = CGSize(width: logicalContentSize.width * z, height: logicalContentSize.height * z)

        paperBackdropView.frame = CGRect(origin: .zero, size: scaledSize)
        paperBackdropView.currentZoomScale = z

        photosContainerView.frame = CGRect(origin: .zero, size: scaledSize)
        for pv in photoViews.values {
            pv.currentZoomScale = z
        }

        // Center horizontally when zoomed out smaller than viewport; leave room at top for slim Chrome tabs
        let boundsW = canvasView.bounds.width
        let horizontalInset = max(0, (boundsW - scaledSize.width) * 0.5)
        canvasView.contentInset = UIEdgeInsets(top: 44, left: horizontalInset, bottom: 150, right: horizontalInset)
    }

    // MARK: - Magnetic Fit-to-Width Zoom ("Clic")

    private var fitToWidthZoomScale: CGFloat {
        guard let nb = notebook, canvasView.bounds.width > 20 else { return 1.0 }
        // Exact width of the page (or page + tiny edge so user sees page boundaries clearly)
        let paperW = nb.paperConfig.paperSize.pointSize.width
        let targetW = paperW + pageHorizontalPadding * 2
        return max(0.25, canvasView.bounds.width / targetW)
    }

    private func updateZoomBounds() {
        let fit = fitToWidthZoomScale
        canvasView.minimumZoomScale = min(0.35, fit * 0.40)
        canvasView.maximumZoomScale = max(5.0, fit * 4.5)
    }

    func snapToFitWidth(animated: Bool, triggerHaptic: Bool) {
        let fit = fitToWidthZoomScale
        updateZoomBounds()
        canvasView.setZoomScale(fit, animated: animated)
        isCurrentlySnappedToWidth = true
        updateScaledBackdropAndInsets()
        if triggerHaptic {
            snapHaptic.impactOccurred(intensity: 0.65)
        }
        refreshCommandBusState()
    }

    @objc private func handleTwoFingerDoubleTap() {
        snapToFitWidth(animated: true, triggerHaptic: true)
    }

    // MARK: - UIScrollViewDelegate (Native PKCanvasView Zooming!)

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        snapHaptic.prepare()
        hasFiredSnapZoneHaptic = false
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateScaledBackdropAndInsets()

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
        if relativeDiff <= 0.065 {
            scrollView.setZoomScale(fit, animated: true)
            isCurrentlySnappedToWidth = true
            if !hasFiredSnapZoneHaptic {
                snapHaptic.impactOccurred(intensity: 0.70)
            }
        } else {
            isCurrentlySnappedToWidth = false
        }
        updateScaledBackdropAndInsets()
        refreshCommandBusState()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !pageRects.isEmpty else { return }
        let z = max(0.1, scrollView.zoomScale)
        let midY = (scrollView.contentOffset.y + scrollView.bounds.height * 0.4) / z
        for (idx, rect) in pageRects.enumerated() {
            if rect.minY - pageGap <= midY && midY <= rect.maxY + pageGap {
                if commandBus.currentPageIndex != idx + 1 {
                    commandBus.currentPageIndex = idx + 1
                }
                return
            }
        }
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingProgrammaticDrawing, let nb = notebook, let firstPage = nb.pages.first else { return }
        store.saveDrawing(canvasView.drawing, notebookID: nb.id, pageID: firstPage.id)

        // Infinite vertical auto-expansion when writing near the bottom of the roll
        if nb.paperConfig.layoutMode == .infiniteVertical, !canvasView.drawing.bounds.isEmpty {
            let maxY = canvasView.drawing.bounds.maxY
            let currentBottom = pageVerticalPadding + firstPage.height
            if maxY > currentBottom - 420 {
                let newHeight = firstPage.height + nb.paperConfig.paperSize.pointSize.height
                store.expandInfinitePageHeight(notebookID: nb.id, pageID: firstPage.id, newHeight: newHeight)
                if let updatedNb = notebook {
                    let savedOffset = canvasView.contentOffset
                    computeLogicalLayout(for: updatedNb)
                    updateScaledBackdropAndInsets()
                    canvasView.contentOffset = savedOffset
                }
            }
        }

        refreshCommandBusState()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if commandBus.eraserAutoReturn && (toolPicker.selectedTool is PKEraserTool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                self.toolPicker.selectedTool = self.lastNonEraserTool
                self.canvasView.tool = self.lastNonEraserTool
                self.syncToolMetadataToBus()
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            }
        }
        refreshCommandBusState()
    }

    // MARK: - PKToolPickerObserver & Precise Width / Color Control

    func toolPickerSelectedToolDidChange(_ toolPicker: PKToolPicker) {
        let selected = toolPicker.selectedTool
        if !(selected is PKEraserTool) {
            lastNonEraserTool = selected
        }
        if isActiveTab {
            syncToolMetadataToBus()
        }
    }

    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        if isActiveTab {
            let visible = toolPicker.isVisible
            if commandBus.isToolPickerVisible != visible {
                commandBus.isToolPickerVisible = visible
            }
        }
    }

    private func syncToolMetadataToBus() {
        let tool = toolPicker.selectedTool
        if let ink = tool as? PKInkingTool {
            commandBus.currentToolIsInking = true
            commandBus.currentToolSupportsWidth = true
            commandBus.currentToolWidth = round(ink.width * 10) / 10
            commandBus.currentToolColorHex = ink.color.hexString
            switch ink.inkType {
            case .monoline:
                commandBus.currentToolLabel = "Monolínea"
                commandBus.currentToolWidthRange = 0.5...24.0
            case .fountainPen:
                commandBus.currentToolLabel = "Caligrafía"
                commandBus.currentToolWidthRange = 0.5...30.0
            case .marker:
                commandBus.currentToolLabel = "Subrayador"
                commandBus.currentToolWidthRange = 4.0...50.0
            case .pen:
                commandBus.currentToolLabel = "Bolígrafo"
                commandBus.currentToolWidthRange = 0.5...24.0
            case .pencil:
                commandBus.currentToolLabel = "Lápiz"
                commandBus.currentToolWidthRange = 0.5...24.0
            case .watercolor:
                commandBus.currentToolLabel = "Acuarela"
                commandBus.currentToolWidthRange = 4.0...60.0
            case .crayon:
                commandBus.currentToolLabel = "Cera"
                commandBus.currentToolWidthRange = 2.0...40.0
            @unknown default:
                commandBus.currentToolLabel = "Trazo"
                commandBus.currentToolWidthRange = 0.5...40.0
            }
        } else if let eraser = tool as? PKEraserTool {
            commandBus.currentToolIsInking = false
            commandBus.currentToolLabel = eraser.eraserType == .bitmap ? "Goma píxel" : "Goma trazo"
            commandBus.currentToolSupportsWidth = (eraser.eraserType == .bitmap)
            commandBus.currentToolWidth = round(eraser.width * 10) / 10
            commandBus.currentToolWidthRange = 2.0...80.0
        } else {
            commandBus.currentToolIsInking = false
            commandBus.currentToolSupportsWidth = false
            commandBus.currentToolLabel = "Lazo"
        }
    }

    func applyPreciseToolWidth(_ width: CGFloat) {
        let rounded = max(0.5, round(width * 10) / 10)
        if let ink = toolPicker.selectedTool as? PKInkingTool {
            let updated = PKInkingTool(ink.inkType, color: ink.color, width: rounded)
            toolPicker.selectedTool = updated
            canvasView.tool = updated
            lastNonEraserTool = updated
        } else if let eraser = toolPicker.selectedTool as? PKEraserTool, eraser.eraserType == .bitmap {
            let updated = PKEraserTool(.bitmap, width: rounded)
            toolPicker.selectedTool = updated
            canvasView.tool = updated
        }
        syncToolMetadataToBus()
    }

    func applyToolColor(hex: String) {
        let baseColor = UIColor(hex: hex)
        if let ink = toolPicker.selectedTool as? PKInkingTool {
            let color = ink.inkType == .marker ? baseColor.withAlphaComponent(0.45) : baseColor
            let updated = PKInkingTool(ink.inkType, color: color, width: ink.width)
            toolPicker.selectedTool = updated
            canvasView.tool = updated
            lastNonEraserTool = updated
        } else if let lastInk = lastNonEraserTool as? PKInkingTool {
            let color = lastInk.inkType == .marker ? baseColor.withAlphaComponent(0.45) : baseColor
            let updated = PKInkingTool(lastInk.inkType, color: color, width: lastInk.width)
            toolPicker.selectedTool = updated
            canvasView.tool = updated
            lastNonEraserTool = updated
        }
        syncToolMetadataToBus()
    }

    // MARK: - Actions (Undo, Redo, Pages, Photos, Crop)

    func performUndo() {
        canvasView.undoManager?.undo()
        if let nb = notebook, let firstPage = nb.pages.first {
            store.saveDrawing(canvasView.drawing, notebookID: nb.id, pageID: firstPage.id)
        }
        refreshCommandBusState()
    }

    func performRedo() {
        canvasView.undoManager?.redo()
        if let nb = notebook, let firstPage = nb.pages.first {
            store.saveDrawing(canvasView.drawing, notebookID: nb.id, pageID: firstPage.id)
        }
        refreshCommandBusState()
    }

    func addPage() {
        guard let nb = notebook, nb.paperConfig.layoutMode == .paginated else { return }
        store.appendPage(to: nb.id)
        refreshLayoutAndPaperConfig()
        if let lastRect = pageRects.last {
            let targetY = max(0, lastRect.minY * canvasView.zoomScale - 20)
            canvasView.setContentOffset(CGPoint(x: canvasView.contentOffset.x, y: targetY), animated: true)
        }
        refreshCommandBusState()
    }

    // MARK: - Photos Management

    private func allImages(in nb: Notebook) -> [CanvasImageItem] {
        nb.pages.first?.images ?? []
    }

    private func rebuildPhotoViews(for nb: Notebook) {
        let items = allImages(in: nb)
        let incomingIDs = Set(items.map(\.id))
        for removedID in Set(photoViews.keys).subtracting(incomingIDs) {
            photoViews[removedID]?.removeFromSuperview()
            photoViews.removeValue(forKey: removedID)
        }
        let z = max(0.1, canvasView.zoomScale)
        for item in items.sorted(by: { $0.zIndex < $1.zIndex }) {
            let src = store.loadImageAsset(filename: item.filename, notebookID: nb.id)
            if let existing = photoViews[item.id] {
                existing.update(item: item, sourceImage: src, zoomScale: z)
                photosContainerView.bringSubviewToFront(existing)
            } else {
                let pv = InteractivePhotoView(item: item, sourceImage: src, zoomScale: z)
                pv.delegate = self
                photosContainerView.addSubview(pv)
                photoViews[item.id] = pv
            }
        }
    }

    func insertImageInVisibleArea(_ image: UIImage) {
        guard let nb = notebook, let firstPage = nb.pages.first,
              let filename = store.saveImageAsset(image, for: nb.id)
        else { return }

        let z = max(0.1, canvasView.zoomScale)
        let visibleCenterLogical = CGPoint(
            x: (canvasView.contentOffset.x + canvasView.bounds.width * 0.5) / z,
            y: (canvasView.contentOffset.y + canvasView.bounds.height * 0.42) / z
        )

        let paperW = nb.paperConfig.paperSize.pointSize.width
        let targetW = min(paperW * 0.55, 320)
        let aspect = max(0.2, image.size.width / max(1, image.size.height))
        let targetH = targetW / aspect

        let clampedX = max(pageHorizontalPadding + 16, min(pageHorizontalPadding + paperW - targetW - 16, visibleCenterLogical.x - targetW / 2))
        let clampedY = max(pageVerticalPadding + 16, visibleCenterLogical.y - targetH / 2)

        var updated = firstPage.images
        let nextZ = (updated.map(\.zIndex).max() ?? 0) + 1
        let item = CanvasImageItem(
            filename: filename,
            x: clampedX,
            y: clampedY,
            width: targetW,
            height: targetH,
            zIndex: nextZ
        )
        updated.append(item)
        store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)

        // Switch briefly to photo-edit mode so user can immediately position/resize their newly placed photo
        commandBus.drawOverPhotosMode = false
        if let updatedNb = notebook {
            rebuildPhotoViews(for: updatedNb)
            if let pv = photoViews[item.id] {
                photoViewDidSelect(pv)
            }
        }
    }

    func applyCrop(_ normalizedRect: CGRect, for request: CropRequest) {
        guard request.notebookID == notebookID,
              let nb = notebook,
              let firstPage = nb.pages.first
        else { return }
        var updated = firstPage.images
        if let idx = updated.firstIndex(where: { $0.id == request.item.id }) {
            let oldCrop = updated[idx].normalizedCropRect
            let oldFrame = updated[idx].frame
            let wRatio = normalizedRect.width / max(0.01, oldCrop.width)
            let hRatio = normalizedRect.height / max(0.01, oldCrop.height)
            updated[idx].normalizedCropRect = normalizedRect
            updated[idx].width = max(48, oldFrame.width * wRatio)
            updated[idx].height = max(48, oldFrame.height * hRatio)
            store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)
            if let refreshedNb = notebook {
                rebuildPhotoViews(for: refreshedNb)
            }
        }
    }

    private func deselectAllPhotos() {
        selectedPhotoID = nil
        for pv in photoViews.values {
            pv.isSelected = false
        }
    }

    // MARK: - InteractivePhotoViewDelegate

    func photoViewDidSelect(_ view: InteractivePhotoView) {
        selectedPhotoID = view.itemID
        for (id, pv) in photoViews {
            pv.isSelected = (id == view.itemID)
        }
        photosContainerView.bringSubviewToFront(view)
    }

    func photoViewDidBeginInteractiveGesture(_ view: InteractivePhotoView) {
        canvasView.panGestureRecognizer.isEnabled = false
    }

    func photoViewDidEndInteractiveGesture(_ view: InteractivePhotoView) {
        canvasView.panGestureRecognizer.isEnabled = true
    }

    func photoViewDidChangeLogicalFrame(_ view: InteractivePhotoView, newLogicalFrame: CGRect, committed: Bool) {
        guard committed, let nb = notebook, let firstPage = nb.pages.first else { return }
        var updated = firstPage.images
        if let idx = updated.firstIndex(where: { $0.id == view.itemID }) {
            updated[idx].frame = newLogicalFrame
            store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)
        }
    }

    func photoViewDidRequestCrop(_ view: InteractivePhotoView) {
        guard let nb = notebook, let firstPage = nb.pages.first,
              let item = firstPage.images.first(where: { $0.id == view.itemID })
        else { return }
        commandBus.cropRequest = CropRequest(notebookID: nb.id, pageID: firstPage.id, item: item)
    }

    func photoViewDidRequestDelete(_ view: InteractivePhotoView) {
        guard let nb = notebook, let firstPage = nb.pages.first else { return }
        var updated = firstPage.images
        updated.removeAll { $0.id == view.itemID }
        if selectedPhotoID == view.itemID { selectedPhotoID = nil }
        store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)
        if let refreshedNb = notebook {
            rebuildPhotoViews(for: refreshedNb)
        }
    }

    func photoViewDidRequestBringToFront(_ view: InteractivePhotoView) {
        guard let nb = notebook, let firstPage = nb.pages.first else { return }
        var updated = firstPage.images
        if let idx = updated.firstIndex(where: { $0.id == view.itemID }) {
            updated[idx].zIndex = (updated.map(\.zIndex).max() ?? 0) + 1
            store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)
            photosContainerView.bringSubviewToFront(view)
        }
    }

    // MARK: - Status Bus

    private func refreshCommandBusState() {
        guard isActiveTab else { return }
        commandBus.canUndo = canvasView.undoManager?.canUndo ?? false
        commandBus.canRedo = canvasView.undoManager?.canRedo ?? false
        let fit = fitToWidthZoomScale
        commandBus.zoomPercentage = max(10, Int(round((canvasView.zoomScale / max(0.001, fit)) * 100)))
        commandBus.isSnappedToWidth = isCurrentlySnappedToWidth
        commandBus.totalPages = max(1, pageRects.count)
    }
}
