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

/// Transparent native PKCanvasView that forwards touches to the sibling `photosContainerView`
/// ONLY when `drawOverPhotosMode == false` and the user taps a photo or its handles.
final class JustACanvasView: PKCanvasView {
    weak var photosContainerView: UIView?
    var drawOverPhotosMode: Bool = true
    var onTapEmptyAreaWhileEditingPhotos: (() -> Void)?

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

@Observable
final class CanvasCommandBus {
    weak var activeController: NotebookCanvasController?

    var canUndo: Bool = false
    var canRedo: Bool = false

    var zoomPercentage: Int = 100
    var isSnappedToWidth: Bool = true
    var currentPageIndex: Int = 1
    var totalPages: Int = 1

    var currentToolWidth: CGFloat = 2.4
    var currentToolColorHex: String = "#FFFFFF"
    var currentToolIsInking: Bool = true
    var currentToolSupportsWidth: Bool = true
    var currentToolLabel: String = "Bolígrafo"
    var currentToolWidthRange: ClosedRange<CGFloat> = 0.5...30.0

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

/// Rock-solid 3-layer sibling architecture:
/// - Layer 0: `paperBackdropView` (viewport-sized sibling behind canvas; draws desk `#18181A`, pages, borders, vector ruled lines)
/// - Layer 1: `photosContainerView` (sibling between paper & ink, projected 1:1 with canvas zoomScale & contentOffset)
/// - Layer 2: `canvasView` (`PKCanvasView`, `isOpaque = false`, `backgroundColor = .clear` — native Metal Retina vector zoom + Apple `PKToolPicker` & Squeeze Arc!)
final class NotebookCanvasController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, InteractivePhotoViewDelegate {
    private(set) var notebookID: UUID
    private let store: LibraryStore
    private let commandBus: CanvasCommandBus

    private let paperBackdropView: PaperBackdropView
    private let photosContainerView = UIView()
    private let canvasView = JustACanvasView()
    private let toolPicker = PKToolPicker()

    private var photoViews: [UUID: InteractivePhotoView] = [:]
    private var selectedPhotoID: UUID?

    private var isActiveTab: Bool = false
    private var logicalContentSize: CGSize = CGSize(width: 595, height: 842)
    private var pageRects: [CGRect] = []
    private var isApplyingProgrammaticDrawing = false
    private var lastNonEraserTool: PKTool = PKInkingTool(.monoline, color: .white, width: 2.4)

    // Magnetic fit-to-width zoom detent state
    private let snapHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var isMagneticallyLocked = true
    private var isCurrentlySnappedToWidth = true
    private var isAdjustingZoomProgrammatically = false
    private var hasPerformedInitialFit = false
    private var lastViewportSize: CGSize = .zero
    private var lastSyncedRevision: Int = -1
    private var pendingInfiniteExpansion = false

    // Layout constants in logical paper points (origin.x == 0 for exact horizontal centering!)
    private let pageGap: CGFloat = 28
    private let topChromeClearance: CGFloat = 104
    private let sideMarginAtFitWidth: CGFloat = 20
    private let infiniteInitialHeight: CGFloat = 12000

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

        // Layer 0: Screen-sized Paper Backdrop (desk + pages + vector ruled lines)
        paperBackdropView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(paperBackdropView)

        // Layer 1: Photos Layer (strictly underneath PencilKit ink!)
        photosContainerView.backgroundColor = .clear
        photosContainerView.clipsToBounds = true
        photosContainerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(photosContainerView)

        // Layer 2: Transparent Native Zooming PKCanvasView
        canvasView.delegate = self
        canvasView.isOpaque = false
        canvasView.backgroundColor = .clear
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = false
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = true
        canvasView.contentInsetAdjustmentBehavior = .never
        canvasView.drawingPolicy = commandBus.allowFingerDrawing ? .anyInput : .pencilOnly
        canvasView.photosContainerView = photosContainerView
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)

        NSLayoutConstraint.activate([
            paperBackdropView.topAnchor.constraint(equalTo: view.topAnchor),
            paperBackdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            paperBackdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            paperBackdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            photosContainerView.topAnchor.constraint(equalTo: view.topAnchor),
            photosContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            photosContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            photosContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        canvasView.onTapEmptyAreaWhileEditingPhotos = { [weak self] in
            self?.deselectAllPhotos()
        }

        let snapTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
        snapTap.numberOfTapsRequired = 2
        snapTap.numberOfTouchesRequired = 2
        canvasView.addGestureRecognizer(snapTap)

        // Attach Apple's genuine PKToolPicker (dock + Apple Pencil Pro Squeeze arc!)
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
        let size = view.bounds.size
        guard size.width > 40 && size.height > 40 else { return }

        let sizeChanged = abs(size.width - lastViewportSize.width) > 1.0 || abs(size.height - lastViewportSize.height) > 1.0
        if !hasPerformedInitialFit {
            lastViewportSize = size
            updateZoomBounds()
            snapToFitWidth(animated: false, triggerHaptic: false, scrollToTop: true)
            hasPerformedInitialFit = true
        } else if sizeChanged {
            lastViewportSize = size
            let wasSnapped = isCurrentlySnappedToWidth
            updateZoomBounds()
            if wasSnapped {
                snapToFitWidth(animated: false, triggerHaptic: false, scrollToTop: false)
            } else {
                updateInsetsAndSyncSiblings()
            }
        } else {
            syncSiblingLayers()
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
            if view.bounds.width > 40 {
                updateZoomBounds()
                snapToFitWidth(animated: false, triggerHaptic: false, scrollToTop: true)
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

    // MARK: - Loading & Logical Geometry

    private func applyInterfaceStyle(for config: PaperConfig) {
        let isDark = config.isDarkBackground
        // Clearly distinct desk color outside the page so OLED #000000 paper edges stand out cleanly!
        let deskColor: UIColor = isDark ? UIColor(hex: "#1A1A1D") : UIColor(hex: "#26262A")
        view.backgroundColor = deskColor
        paperBackdropView.deskColor = deskColor
        paperBackdropView.paperConfig = config

        let style: UIUserInterfaceStyle = isDark ? .dark : .light
        canvasView.overrideUserInterfaceStyle = style
        toolPicker.colorUserInterfaceStyle = style
    }

    private func loadNotebookContent() {
        guard let nb = notebook else { return }
        applyInterfaceStyle(for: nb.paperConfig)

        // Ensure infinite notebooks start tall enough that writing never triggers frequent resizing
        if nb.paperConfig.layoutMode == .infiniteVertical,
           let first = nb.pages.first,
           first.height < infiniteInitialHeight {
            store.expandInfinitePageHeight(notebookID: nb.id, pageID: first.id, newHeight: infiniteInitialHeight)
        }

        if let refreshedNb = notebook {
            computeLogicalLayout(for: refreshedNb, preserveScrollAndZoom: false)
            isApplyingProgrammaticDrawing = true
            if let firstPage = refreshedNb.pages.first {
                canvasView.drawing = store.loadDrawing(notebookID: refreshedNb.id, pageID: firstPage.id)
            } else {
                canvasView.drawing = PKDrawing()
            }
            isApplyingProgrammaticDrawing = false
            rebuildPhotoViews(for: refreshedNb)
        }
        updateZoomBounds()
        updateInsetsAndSyncSiblings()
    }

    private func refreshLayoutAndPaperConfig() {
        guard let nb = notebook else { return }
        applyInterfaceStyle(for: nb.paperConfig)

        if nb.paperConfig.layoutMode == .infiniteVertical,
           let first = nb.pages.first,
           first.height < infiniteInitialHeight {
            store.expandInfinitePageHeight(notebookID: nb.id, pageID: first.id, newHeight: infiniteInitialHeight)
        }

        guard let refreshedNb = notebook else { return }
        computeLogicalLayout(for: refreshedNb, preserveScrollAndZoom: true)
        rebuildPhotoViews(for: refreshedNb)
        updateZoomBounds()
        updateInsetsAndSyncSiblings()
    }

    private func computeLogicalLayout(for nb: Notebook, preserveScrollAndZoom: Bool) {
        let paperW = nb.paperConfig.paperSize.pointSize.width
        let isPaginated = nb.paperConfig.layoutMode == .paginated

        var rects: [CGRect] = []
        var yCursor: CGFloat = 0

        if isPaginated {
            for page in nb.pages {
                rects.append(CGRect(x: 0, y: yCursor, width: paperW, height: page.height))
                yCursor += page.height + pageGap
            }
            yCursor = max(nb.paperConfig.paperSize.pointSize.height, yCursor - pageGap)
        } else {
            let h = max(infiniteInitialHeight, nb.pages.first?.height ?? infiniteInitialHeight)
            rects.append(CGRect(x: 0, y: 0, width: paperW, height: h))
            yCursor = h
        }

        pageRects = rects
        logicalContentSize = CGSize(width: paperW, height: yCursor)
        paperBackdropView.paperConfig = nb.paperConfig
        paperBackdropView.pageRects = rects

        if preserveScrollAndZoom {
            let z = max(0.1, canvasView.zoomScale)
            let savedOffset = canvasView.contentOffset
            // Never toggle zoomScale while updating contentSize; just set zoomed contentSize directly!
            canvasView.contentSize = CGSize(width: logicalContentSize.width * z, height: logicalContentSize.height * z)
            canvasView.contentOffset = savedOffset
        } else {
            isAdjustingZoomProgrammatically = true
            canvasView.zoomScale = 1.0
            canvasView.contentSize = logicalContentSize
            isAdjustingZoomProgrammatically = false
        }
    }

    private func updateInsetsAndSyncSiblings() {
        let z = max(0.05, canvasView.zoomScale)
        let scaledW = logicalContentSize.width * z
        let boundsW = canvasView.bounds.width
        let horizontalInset = max(0, (boundsW - scaledW) * 0.5)
        let topInset = view.safeAreaInsets.top + topChromeClearance
        let bottomInset: CGFloat = 170

        let desiredInsets = UIEdgeInsets(top: topInset, left: horizontalInset, bottom: bottomInset, right: horizontalInset)
        if canvasView.contentInset != desiredInsets {
            canvasView.contentInset = desiredInsets
        }
        syncSiblingLayers()
    }

    private func syncSiblingLayers() {
        let z = max(0.05, canvasView.zoomScale)
        let offset = canvasView.contentOffset
        paperBackdropView.canvasZoomScale = z
        paperBackdropView.canvasContentOffset = offset
        for pv in photoViews.values {
            pv.syncViewport(zoomScale: z, contentOffset: offset)
        }
    }

    // MARK: - Magnetic Fit-to-Width Zoom ("Clic" at 100% Width!)

    private var fitToWidthZoomScale: CGFloat {
        guard let nb = notebook, view.bounds.width > 40 else { return 1.0 }
        let paperW = nb.paperConfig.paperSize.pointSize.width
        let usableWidth = max(120, view.bounds.width - sideMarginAtFitWidth)
        return max(0.25, usableWidth / paperW)
    }

    private func updateZoomBounds() {
        let fit = fitToWidthZoomScale
        canvasView.minimumZoomScale = min(0.30, fit * 0.35)
        canvasView.maximumZoomScale = max(5.0, fit * 4.5)
    }

    func snapToFitWidth(animated: Bool, triggerHaptic: Bool, scrollToTop: Bool = false) {
        let fit = fitToWidthZoomScale
        updateZoomBounds()
        canvasView.layoutIfNeeded()

        isAdjustingZoomProgrammatically = true
        canvasView.setZoomScale(fit, animated: animated)
        isAdjustingZoomProgrammatically = false

        isCurrentlySnappedToWidth = true
        isMagneticallyLocked = true
        updateInsetsAndSyncSiblings()

        // Center horizontally cleanly and optionally start at top of page 1
        let targetX = -canvasView.contentInset.left
        let targetY = scrollToTop ? -canvasView.contentInset.top : canvasView.contentOffset.y
        canvasView.setContentOffset(CGPoint(x: targetX, y: targetY), animated: animated)
        syncSiblingLayers()

        if triggerHaptic {
            snapHaptic.impactOccurred(intensity: 0.7)
        }
        refreshCommandBusState()
    }

    @objc private func handleTwoFingerDoubleTap() {
        snapToFitWidth(animated: true, triggerHaptic: true, scrollToTop: false)
    }

    // MARK: - UIScrollViewDelegate (Native PKCanvasView Zoom + Magnetic Detent)

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        snapHaptic.prepare()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !isAdjustingZoomProgrammatically {
            let fit = fitToWidthZoomScale
            let relDiff = abs(scrollView.zoomScale - fit) / max(0.001, fit)

            if isMagneticallyLocked {
                // Stay magnetically clicked to exact fit-to-width until the user deliberately pinches > 6% away
                if relDiff < 0.06 {
                    isAdjustingZoomProgrammatically = true
                    scrollView.zoomScale = fit
                    isAdjustingZoomProgrammatically = false
                    isCurrentlySnappedToWidth = true
                } else {
                    // User deliberately broke out of the magnetic click
                    isMagneticallyLocked = false
                    isCurrentlySnappedToWidth = false
                }
            } else {
                // Passing back through the 100% width sweet spot -> snap & fire crisp haptic "clic"!
                if relDiff < 0.035 {
                    isMagneticallyLocked = true
                    isCurrentlySnappedToWidth = true
                    isAdjustingZoomProgrammatically = true
                    scrollView.zoomScale = fit
                    isAdjustingZoomProgrammatically = false
                    snapHaptic.impactOccurred(intensity: 0.7)
                } else {
                    isCurrentlySnappedToWidth = false
                }
            }
        }

        updateInsetsAndSyncSiblings()
        refreshCommandBusState()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        let fit = fitToWidthZoomScale
        let relDiff = abs(scale - fit) / max(0.001, fit)
        if relDiff <= 0.065 {
            isAdjustingZoomProgrammatically = true
            scrollView.setZoomScale(fit, animated: true)
            isAdjustingZoomProgrammatically = false
            if !isCurrentlySnappedToWidth {
                snapHaptic.impactOccurred(intensity: 0.7)
            }
            isCurrentlySnappedToWidth = true
            isMagneticallyLocked = true
        } else {
            isCurrentlySnappedToWidth = false
            isMagneticallyLocked = false
        }
        updateInsetsAndSyncSiblings()
        refreshCommandBusState()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncSiblingLayers()

        guard !pageRects.isEmpty else { return }
        let z = max(0.05, scrollView.zoomScale)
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

        // Defer infinite page expansion until AFTER the stroke finishes so active ink NEVER glitches!
        if nb.paperConfig.layoutMode == .infiniteVertical,
           !canvasView.drawing.bounds.isEmpty,
           canvasView.drawing.bounds.maxY > firstPage.height - 900 {
            pendingInfiniteExpansion = true
        }

        refreshCommandBusState()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        // Safely expand infinite canvas AFTER lifting the Apple Pencil (zero mid-stroke jump!)
        if pendingInfiniteExpansion, let nb = notebook, let firstPage = nb.pages.first, nb.paperConfig.layoutMode == .infiniteVertical {
            pendingInfiniteExpansion = false
            let newHeight = firstPage.height + 6000
            store.expandInfinitePageHeight(notebookID: nb.id, pageID: firstPage.id, newHeight: newHeight)
            if let refreshed = notebook {
                computeLogicalLayout(for: refreshed, preserveScrollAndZoom: true)
                syncSiblingLayers()
            }
        }

        // Auto-return eraser: restore previous pen when lifting Apple Pencil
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

    // MARK: - PKToolPickerObserver & Precise Width / Color Sync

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
            let z = max(0.1, canvasView.zoomScale)
            let targetY = lastRect.minY * z - canvasView.contentInset.top
            canvasView.setContentOffset(CGPoint(x: canvasView.contentOffset.x, y: targetY), animated: true)
        }
        refreshCommandBusState()
    }

    // MARK: - Photos Management

    private func rebuildPhotoViews(for nb: Notebook) {
        let items = nb.pages.first?.images ?? []
        let incomingIDs = Set(items.map(\.id))
        for removedID in Set(photoViews.keys).subtracting(incomingIDs) {
            photoViews[removedID]?.removeFromSuperview()
            photoViews.removeValue(forKey: removedID)
        }
        let z = max(0.05, canvasView.zoomScale)
        let offset = canvasView.contentOffset
        for item in items.sorted(by: { $0.zIndex < $1.zIndex }) {
            let src = store.loadImageAsset(filename: item.filename, notebookID: nb.id)
            if let existing = photoViews[item.id] {
                existing.update(item: item, sourceImage: src, zoomScale: z, contentOffset: offset)
                photosContainerView.bringSubviewToFront(existing)
            } else {
                let pv = InteractivePhotoView(item: item, sourceImage: src, zoomScale: z, contentOffset: offset)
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

        let z = max(0.05, canvasView.zoomScale)
        let visibleCenterLogical = CGPoint(
            x: (canvasView.contentOffset.x + canvasView.bounds.width * 0.5) / z,
            y: (canvasView.contentOffset.y + canvasView.bounds.height * 0.45) / z
        )

        let paperW = nb.paperConfig.paperSize.pointSize.width
        let targetW = min(paperW * 0.55, 320)
        let aspect = max(0.2, image.size.width / max(1, image.size.height))
        let targetH = targetW / aspect

        let clampedX = max(16, min(paperW - targetW - 16, visibleCenterLogical.x - targetW / 2))
        let clampedY = max(16, visibleCenterLogical.y - targetH / 2)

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
