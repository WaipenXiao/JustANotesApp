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

/// Transparent native PKCanvasView sitting cleanly ABOVE `documentStageView` (paper + photos).
/// - Suppresses "Select All | Insert Space" popup menu unless using Lasso.
/// - Restores First Responder automatically on Apple Pencil Pro hover/touch so Squeeze & Double-Tap always work.
/// - Disables PencilKit drawing gesture completely in Image Edit mode so touching outside images never draws.
final class JustACanvasView: PKCanvasView {
    weak var photosContainerView: UIView?
    var drawOverPhotosMode: Bool = true
    var onTapEmptyAreaWhileEditingPhotos: (() -> Void)?
    var onEnsureFirstResponder: (() -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if !(tool is PKLassoTool) {
            return false
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        updateSelectionTapSuppression()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateSelectionTapSuppression()
    }

    /// Disables PencilKit's internal single-finger tap gesture that triggers the "Select All | Insert Space"
    /// edit menu whenever the active tool is NOT the Lasso tool.
    func updateSelectionTapSuppression() {
        let isLasso = (tool is PKLassoTool)
        func walk(_ v: UIView) {
            for gr in v.gestureRecognizers ?? [] {
                if let tap = gr as? UITapGestureRecognizer,
                   tap.numberOfTapsRequired == 1,
                   tap.numberOfTouchesRequired == 1 {
                    tap.isEnabled = isLasso
                }
            }
            for sub in v.subviews {
                walk(sub)
            }
        }
        walk(self)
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

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onEnsureFirstResponder?()
        super.touchesBegan(touches, with: event)
    }
}

@Observable
final class CanvasCommandBus {
    private static let eraserAutoReturnKey = "justanotesapp.eraserAutoReturn"

    weak var activeController: NotebookCanvasController?

    var canUndo: Bool = false
    var canRedo: Bool = false

    var zoomPercentage: Int = 100
    var isSnappedToWidth: Bool = true
    var currentPageIndex: Int = 1
    var totalPages: Int = 1
    /// Bottom clearance needed when Apple's floating PKToolPicker pill rests in the bottom-left corner.
    var toolPickerLeftBottomInset: CGFloat = 0

    var currentToolWidth: CGFloat = 2.4
    var currentToolColorHex: String = "#FFFFFF"
    var currentToolIsInking: Bool = true
    var currentToolSupportsWidth: Bool = true
    var currentToolLabel: String = "Bolígrafo"
    var currentToolWidthRange: ClosedRange<CGFloat> = 0.5...30.0

    /// Persisted in UserDefaults; enabled by default!
    var eraserAutoReturn: Bool {
        didSet {
            UserDefaults.standard.set(eraserAutoReturn, forKey: Self.eraserAutoReturnKey)
        }
    }

    var drawOverPhotosMode: Bool = true {
        didSet { activeController?.syncInteractionModes() }
    }
    var allowFingerDrawing: Bool = false {
        didSet { activeController?.syncInteractionModes() }
    }

    var cropRequest: CropRequest?
    let paletteStore = ToolPaletteStore()
    var showingPaletteEditor: Bool = false

    init() {
        if UserDefaults.standard.object(forKey: Self.eraserAutoReturnKey) == nil {
            self.eraserAutoReturn = true
            UserDefaults.standard.set(true, forKey: Self.eraserAutoReturnKey)
        } else {
            self.eraserAutoReturn = UserDefaults.standard.bool(forKey: Self.eraserAutoReturnKey)
        }
    }

    func undo() {
        activeController?.performUndo()
    }

    func redo() {
        activeController?.performRedo()
    }

    func snapToFitWidth() {
        activeController?.snapToFitWidth(animated: true, triggerHaptic: true)
    }

    func restorePencilResponder() {
        activeController?.ensurePencilResponderActive()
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

/// Official, zero-hack, zero-delay architecture:
/// - `documentStageView` (sibling strictly behind transparent `canvasView`) holds `documentPaperView` + `photosContainerView`.
/// - Synchronized in the SAME CoreAnimation GPU transaction (`CATransaction.setDisableActions(true)`) via `layer.transform`
///   -> 100% guaranteed visible on iPadOS 26 + 0ms delay during pinch/scroll!
/// - `canvasView` (`PKCanvasView`, `isOpaque = false`, `backgroundColor = .clear`) handles native Retina vector ink + always-on Apple `PKToolPicker`.
final class NotebookCanvasController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, InteractivePhotoViewDelegate, UIGestureRecognizerDelegate {
    private(set) var notebookID: UUID
    private let store: LibraryStore
    private let commandBus: CanvasCommandBus

    private let documentStageView = UIView()
    private let documentPaperView: DocumentPaperView
    private let photosContainerView = UIView()
    private let canvasView = JustACanvasView()
    private var toolPicker: PKToolPicker!

    private var photoViews: [UUID: InteractivePhotoView] = [:]
    private var selectedPhotoID: UUID?

    private var isActiveTab: Bool = false
    private var logicalContentSize: CGSize = CGSize(width: 595, height: 842)
    private var pageRects: [CGRect] = []
    private var isApplyingProgrammaticDrawing = false
    private var lastNonEraserTool: PKTool = PKInkingTool(.monoline, color: .black, width: 2.0)
    private var lastNonEraserItemIdentifier: String?
    private var lastBuiltPaletteRevision: Int = -1
    private var lastBuiltIsDarkPaper: Bool?
    private var debouncedPickerSyncWorkItem: DispatchWorkItem?

    private let snapHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private var isCurrentlySnappedToWidth = true
    private var hasPerformedInitialFit = false
    private var lastViewportSize: CGSize = .zero
    private var lastSyncedRevision: Int = -1
    private var pendingInfiniteExpansion = false

    // Custom pinch recognizer for deterministic live 100% magnetic detent + strict horizontal lock <= 100%
    private lazy var customPinchGesture: UIPinchGestureRecognizer = {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handleCustomPinch(_:)))
        pinch.delegate = self
        pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        return pinch
    }()
    private var isHandlingCustomPinch = false
    private var pinchBaseScale: CGFloat = 1.0
    private var pinchGestureScaleAnchor: CGFloat = 1.0
    private var pinchAnchorDocPoint: CGPoint = .zero
    private var pinchLastValidLocInView: CGPoint = .zero
    private var pinchLockedInDetent = false
    private var pinchDetentEntryGestureScale: CGFloat = 1.0
    private var pinchCanCaptureDetent = true
    private var pinchPreviousCandidateU: CGFloat = 1.0

    private let pageGap: CGFloat = 24
    private let topChromeClearance: CGFloat = 104

    init(notebookID: UUID, store: LibraryStore, commandBus: CanvasCommandBus) {
        self.notebookID = notebookID
        self.store = store
        self.commandBus = commandBus
        let initialConfig = store.notebook(by: notebookID)?.paperConfig ?? PaperConfig()
        self.documentPaperView = DocumentPaperView(paperConfig: initialConfig)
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

        // Layer 0+1: GPU-transformed sibling stage strictly behind transparent PKCanvasView
        // Anchor point (0, 0) makes CATransform3D(scale) + translation map 1:1 to PKCanvasView coordinates!
        documentStageView.backgroundColor = .clear
        documentStageView.isOpaque = false
        documentStageView.clipsToBounds = false
        documentStageView.layer.anchorPoint = CGPoint(x: 0, y: 0)
        documentStageView.layer.position = .zero
        view.addSubview(documentStageView)

        documentStageView.addSubview(documentPaperView)

        photosContainerView.backgroundColor = .clear
        photosContainerView.clipsToBounds = false
        documentStageView.addSubview(photosContainerView)

        // Layer 2: Transparent Native Zooming PKCanvasView
        canvasView.delegate = self
        canvasView.isOpaque = false
        canvasView.backgroundColor = .clear
        canvasView.alwaysBounceVertical = true
        canvasView.alwaysBounceHorizontal = false
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = true
        canvasView.contentInsetAdjustmentBehavior = .never
        canvasView.photosContainerView = photosContainerView
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)

        NSLayoutConstraint.activate([
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        canvasView.onTapEmptyAreaWhileEditingPhotos = { [weak self] in
            self?.deselectAllPhotos()
        }
        canvasView.onEnsureFirstResponder = { [weak self] in
            self?.ensurePencilResponderActive()
        }

        // Apple Pencil Pro Hover guarantees First Responder & gestures (Double-Tap & Squeeze) stay alive 100% always!
        let hoverGesture = UIHoverGestureRecognizer(target: self, action: #selector(handlePencilHover(_:)))
        canvasView.addGestureRecognizer(hoverGesture)

        // Replace UIScrollView's built-in pinch with our deterministic pinch handler so we get:
        // 1) Strict vertical-only locking whenever zoom <= 100% (even mid-pinch)
        // 2) Live magnetic 100% detent with haptic click & zero-jump smooth breakaway while pinching
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.addGestureRecognizer(customPinchGesture)

        // Two-finger double tap snaps back to exact 100% width
        let snapTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
        snapTap.numberOfTapsRequired = 2
        snapTap.numberOfTouchesRequired = 2
        canvasView.addGestureRecognizer(snapTap)

        // Always-on customizable Apple PKToolPicker (dock + Apple Pencil Pro Squeeze arc + Double-Tap!)
        let initialIsDark = notebook?.paperConfig.isDarkBackground ?? true
        rebuildToolPicker(forDarkPaper: initialIsDark)

        loadNotebookContent()
        syncInteractionModes()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if isActiveTab {
            ensurePencilResponderActive()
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
                updateInsetsAndSyncGPUStage()
            }
        } else {
            syncGPUStageTransform()
        }
    }

    @objc private func handlePencilHover(_ gesture: UIHoverGestureRecognizer) {
        if gesture.state == .began {
            ensurePencilResponderActive()
        }
    }

    // MARK: - SwiftUI Sync

    func syncFromSwiftUI(notebookID: UUID, revision: Int, paletteRevision: Int, isActive: Bool) {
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

        if lastBuiltPaletteRevision != paletteRevision {
            let isDark = notebook?.paperConfig.isDarkBackground ?? true
            rebuildToolPicker(forDarkPaper: isDark)
        }

        syncInteractionModes()

        if becameActive {
            ensurePencilResponderActive()
        } else if becameInactive {
            toolPicker?.setVisible(false, forFirstResponder: canvasView)
            canvasView.resignFirstResponder()
        }

        if isActive {
            syncToolMetadataToBus()
            refreshCommandBusState()
        }
    }

    func ensurePencilResponderActive() {
        guard isActiveTab, view.window != nil else { return }
        if let nb = notebook {
            applyInterfaceStyle(for: nb.paperConfig)
        }
        // Always keep Apple's native PKToolPicker active!
        toolPicker?.setVisible(true, forFirstResponder: canvasView)
        if !canvasView.isFirstResponder {
            canvasView.becomeFirstResponder()
        }
        canvasView.updateSelectionTapSuppression()
        updateToolPickerSidebarClearance()
        syncToolMetadataToBus()
        refreshCommandBusState()
    }

    private func rebuildToolPicker(forDarkPaper isDark: Bool, preserveSelectionIdentifier: String? = nil) {
        debouncedPickerSyncWorkItem?.cancel()
        let previousSelectedID = preserveSelectionIdentifier ?? toolPicker?.selectedToolItemIdentifier

        if let oldPicker = toolPicker {
            oldPicker.setVisible(false, forFirstResponder: canvasView)
            oldPicker.removeObserver(canvasView)
            oldPicker.removeObserver(self)
        }

        let items = commandBus.paletteStore.makePKToolPickerItems(forDarkPaper: isDark)
        let picker = PKToolPicker(toolItems: items)
        picker.colorUserInterfaceStyle = isDark ? .dark : .light
        picker.accessoryItem = UIBarButtonItem(
            title: "Paleta",
            image: UIImage(systemName: "slider.horizontal.3"),
            primaryAction: UIAction { [weak self] _ in
                self?.commandBus.showingPaletteEditor = true
            }
        )

        if let prevID = previousSelectedID, items.contains(where: { $0.identifier == prevID }) {
            picker.selectedToolItemIdentifier = prevID
        } else if let first = items.first {
            picker.selectedToolItemIdentifier = first.identifier
        }

        picker.addObserver(canvasView)
        picker.addObserver(self)
        self.toolPicker = picker
        self.lastBuiltPaletteRevision = commandBus.paletteStore.revision
        self.lastBuiltIsDarkPaper = isDark

        applySelectedToolItem(from: picker)

        if isActiveTab, view.window != nil {
            picker.setVisible(true, forFirstResponder: canvasView)
            if !canvasView.isFirstResponder {
                canvasView.becomeFirstResponder()
            }
            updateToolPickerSidebarClearance()
        }
        canvasView.updateSelectionTapSuppression()
        if isActiveTab {
            syncToolMetadataToBus()
        }
    }

    private func applySelectedToolItem(from picker: PKToolPicker) {
        let item = picker.selectedToolItem
        if let inkItem = item as? PKToolPickerInkingItem {
            canvasView.tool = inkItem.inkingTool
            lastNonEraserTool = inkItem.inkingTool
            lastNonEraserItemIdentifier = item.identifier
        } else if let eraserItem = item as? PKToolPickerEraserItem {
            canvasView.tool = eraserItem.eraserTool
        } else if item is PKToolPickerLassoItem {
            let lasso = PKLassoTool()
            canvasView.tool = lasso
            lastNonEraserTool = lasso
            lastNonEraserItemIdentifier = item.identifier
        }
    }

    func syncInteractionModes() {
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.drawOverPhotosMode = commandBus.drawOverPhotosMode
        canvasView.drawingGestureRecognizer.isEnabled = commandBus.drawOverPhotosMode
        canvasView.drawingPolicy = commandBus.allowFingerDrawing ? .anyInput : .pencilOnly
        if commandBus.drawOverPhotosMode {
            deselectAllPhotos()
        }
    }

    // MARK: - Loading & Progressive Infinite Height

    private func applyInterfaceStyle(for config: PaperConfig) {
        let isDark = config.isDarkBackground
        let deskColor: UIColor = isDark ? UIColor(hex: "#1A1A1D") : UIColor(hex: "#26262A")
        view.backgroundColor = deskColor

        let style: UIUserInterfaceStyle = isDark ? .dark : .light
        canvasView.overrideUserInterfaceStyle = style
        toolPicker?.colorUserInterfaceStyle = style
        if let builtDark = lastBuiltIsDarkPaper, builtDark != isDark {
            rebuildToolPicker(forDarkPaper: isDark)
        }
    }

    private func loadNotebookContent() {
        guard let nb = notebook else { return }
        applyInterfaceStyle(for: nb.paperConfig)

        isApplyingProgrammaticDrawing = true
        let loadedDrawing: PKDrawing
        if let firstPage = nb.pages.first {
            loadedDrawing = store.loadDrawing(notebookID: nb.id, pageID: firstPage.id)
        } else {
            loadedDrawing = PKDrawing()
        }
        canvasView.drawing = loadedDrawing
        isApplyingProgrammaticDrawing = false

        if nb.paperConfig.layoutMode == .infiniteVertical, let first = nb.pages.first {
            let baseH = nb.paperConfig.paperSize.pointSize.height
            let minInitialH = baseH * 1.5
            let drawingMaxY = loadedDrawing.bounds.isEmpty ? 0 : loadedDrawing.bounds.maxY
            let imagesMaxY = first.images.map(\.frame.maxY).max() ?? 0
            let neededH = max(minInitialH, max(drawingMaxY, imagesMaxY) + baseH * 0.75)
            if abs(first.height - neededH) > baseH {
                store.setInfinitePageHeight(notebookID: nb.id, pageID: first.id, newHeight: neededH)
            }
        }

        if let refreshed = notebook {
            computeLogicalLayout(for: refreshed, preserveScrollAndZoom: false)
            rebuildPhotoViews(for: refreshed)
        }
        updateZoomBounds()
        updateInsetsAndSyncGPUStage()
    }

    private func refreshLayoutAndPaperConfig() {
        guard let nb = notebook else { return }
        applyInterfaceStyle(for: nb.paperConfig)
        computeLogicalLayout(for: nb, preserveScrollAndZoom: true)
        rebuildPhotoViews(for: nb)
        updateZoomBounds()
        updateInsetsAndSyncGPUStage()
    }

    private func computeLogicalLayout(for nb: Notebook, preserveScrollAndZoom: Bool) {
        let paperW = nb.paperConfig.paperSize.pointSize.width
        let baseH = nb.paperConfig.paperSize.pointSize.height
        let isPaginated = nb.paperConfig.layoutMode == .paginated

        var rects: [CGRect] = []
        var yCursor: CGFloat = 0

        if isPaginated {
            for page in nb.pages {
                rects.append(CGRect(x: 0, y: yCursor, width: paperW, height: page.height))
                yCursor += page.height + pageGap
            }
            yCursor = max(baseH, yCursor - pageGap)
        } else {
            let h = max(baseH * 1.5, nb.pages.first?.height ?? (baseH * 1.5))
            rects.append(CGRect(x: 0, y: 0, width: paperW, height: h))
            yCursor = h
        }

        pageRects = rects
        logicalContentSize = CGSize(width: paperW, height: yCursor)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        documentStageView.bounds = CGRect(origin: .zero, size: logicalContentSize)
        documentPaperView.update(paperConfig: nb.paperConfig, pageRects: rects, logicalSize: logicalContentSize)
        photosContainerView.frame = CGRect(origin: .zero, size: logicalContentSize)
        CATransaction.commit()

        if preserveScrollAndZoom {
            let z = max(0.1, canvasView.zoomScale)
            let savedOffset = canvasView.contentOffset
            canvasView.contentSize = CGSize(width: logicalContentSize.width * z, height: logicalContentSize.height * z)
            canvasView.contentOffset = savedOffset
        } else {
            canvasView.zoomScale = 1.0
            canvasView.contentSize = logicalContentSize
        }
        syncGPUStageTransform()
    }

    private func updateInsetsAndSyncGPUStage() {
        let z = max(0.05, canvasView.zoomScale)
        let scaledW = logicalContentSize.width * z
        let boundsW = canvasView.bounds.width
        let horizontalInset = max(0, (boundsW - scaledW) * 0.5)
        let topInset = view.safeAreaInsets.top + topChromeClearance
        let bottomInset: CGFloat = 170

        let desired = UIEdgeInsets(top: topInset, left: horizontalInset, bottom: bottomInset, right: horizontalInset)
        if canvasView.contentInset != desired {
            canvasView.contentInset = desired
        }
        canvasView.showsHorizontalScrollIndicator = z > fitToWidthZoomScale + 0.005

        if !isHandlingCustomPinch && z <= fitToWidthZoomScale + 0.005 {
            let lockedX = -horizontalInset
            if abs(canvasView.contentOffset.x - lockedX) > 0.5 {
                canvasView.contentOffset.x = lockedX
            }
        }
        syncGPUStageTransform()
    }

    /// Synchronizes `documentStageView` (paper + ruled lines + photos) in the exact same CoreAnimation
    /// GPU commit transaction as `PKCanvasView` — ZERO 1-frame lag, 100% visible on iPadOS 26!
    private func syncGPUStageTransform() {
        let z = max(0.05, canvasView.zoomScale)
        let offset = canvasView.contentOffset

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let affine = CGAffineTransform(scaleX: z, y: z)
            .concatenating(CGAffineTransform(translationX: -offset.x, y: -offset.y))
        documentStageView.layer.transform = CATransform3DMakeAffineTransform(affine)
        CATransaction.commit()
    }

    // MARK: - Exact 100.0% Screen Width Fit & Smooth Magnetic Haptic Detent

    private var fitToWidthZoomScale: CGFloat {
        guard let nb = notebook, view.bounds.width > 40 else { return 1.0 }
        let paperW = nb.paperConfig.paperSize.pointSize.width
        return max(0.25, view.bounds.width / paperW)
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
        canvasView.setZoomScale(fit, animated: animated)
        isCurrentlySnappedToWidth = true
        updateInsetsAndSyncGPUStage()

        let targetX = -canvasView.contentInset.left
        let targetY = scrollToTop ? -canvasView.contentInset.top : canvasView.contentOffset.y
        canvasView.setContentOffset(CGPoint(x: targetX, y: targetY), animated: animated)
        syncGPUStageTransform()
        documentPaperView.updateLineCrispness(forZoom: fit)

        if triggerHaptic {
            snapHaptic.impactOccurred(intensity: 0.7)
        }
        refreshCommandBusState()
    }

    @objc private func handleTwoFingerDoubleTap() {
        snapToFitWidth(animated: true, triggerHaptic: true, scrollToTop: false)
    }

    // MARK: - Custom Live Magnetic Pinch & Strict Horizontal Lock

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === customPinchGesture || otherGestureRecognizer === customPinchGesture {
            let other = (gestureRecognizer === customPinchGesture) ? otherGestureRecognizer : gestureRecognizer
            // Allow recognizing alongside scroll pan so pan doesn't block pinch startup;
            // once customPinch begins, it cancels pan cleanly for exclusive 0-fight control.
            return other === canvasView.panGestureRecognizer
        }
        return false
    }

    @objc private func handleCustomPinch(_ gesture: UIPinchGestureRecognizer) {
        let fit = fitToWidthZoomScale
        let minZ = canvasView.minimumZoomScale
        let maxZ = canvasView.maximumZoomScale

        switch gesture.state {
        case .began:
            isHandlingCustomPinch = true
            snapHaptic.prepare()

            // Stop ongoing deceleration and cancel active scroll pan so pinch owns zoom+pan exclusively
            canvasView.setContentOffset(canvasView.contentOffset, animated: false)
            if canvasView.panGestureRecognizer.state == .began || canvasView.panGestureRecognizer.state == .changed {
                canvasView.panGestureRecognizer.isEnabled = false
                canvasView.panGestureRecognizer.isEnabled = true
            }

            let startScale = max(minZ, min(maxZ, canvasView.zoomScale))
            let startU = startScale / max(0.001, fit)

            pinchBaseScale = startScale
            pinchGestureScaleAnchor = max(0.01, gesture.scale)
            pinchPreviousCandidateU = startU

            let loc = gesture.location(in: view)
            pinchLastValidLocInView = loc
            let offset = canvasView.contentOffset
            pinchAnchorDocPoint = CGPoint(
                x: (loc.x + offset.x) / max(0.001, startScale),
                y: (loc.y + offset.y) / max(0.001, startScale)
            )

            if abs(startU - 1.0) <= 0.015 {
                // Already snapped at 100%: start inside magnetic detent with subtle breakaway resistance
                pinchLockedInDetent = true
                pinchDetentEntryGestureScale = max(0.01, gesture.scale)
                pinchCanCaptureDetent = false
                isCurrentlySnappedToWidth = true
            } else {
                pinchLockedInDetent = false
                pinchCanCaptureDetent = true
                isCurrentlySnappedToWidth = false
            }

        case .changed:
            guard isHandlingCustomPinch else { return }
            let gScale = max(0.01, gesture.scale)

            let loc: CGPoint
            if gesture.numberOfTouches >= 2 {
                loc = gesture.location(in: view)
                pinchLastValidLocInView = loc
            } else {
                loc = pinchLastValidLocInView
            }

            // Firm sweet-spot live magnetic detent at exact 100.0% width:
            // - Captures cleanly when approaching within ±3.2% OR crossing 100% in a fast pinch frame
            // - Holds with clear, tactile resistance across ±9.5% finger travel so hitting 100% feels unmistakable
            // - Releases continuously from exact 1.000 (0% jump) once user pushes past ±9.5%
            let enterThreshold: CGFloat = 0.032
            let breakawayRatio: CGFloat = 0.095
            let rearmDistance: CGFloat = 0.055

            let effectiveScale: CGFloat
            if pinchLockedInDetent {
                let ratioFromLock = gScale / max(0.001, pinchDetentEntryGestureScale)
                if abs(ratioFromLock - 1.0) >= breakawayRatio {
                    // Continuous zero-jump breakaway from 100.0%
                    pinchLockedInDetent = false
                    pinchCanCaptureDetent = false
                    pinchBaseScale = fit
                    pinchGestureScaleAnchor = gScale
                    pinchPreviousCandidateU = 1.0
                    isCurrentlySnappedToWidth = false
                    effectiveScale = fit
                } else {
                    effectiveScale = fit
                    isCurrentlySnappedToWidth = true
                }
            } else {
                let rawScale = pinchBaseScale * (gScale / max(0.001, pinchGestureScaleAnchor))
                let clampedRaw = max(minZ, min(maxZ, rawScale))
                if rawScale != clampedRaw {
                    // Prevent dead slack when reversing direction at min/max zoom bounds
                    pinchBaseScale = clampedRaw
                    pinchGestureScaleAnchor = gScale
                }
                let candidateU = clampedRaw / max(0.001, fit)

                if !pinchCanCaptureDetent && abs(candidateU - 1.0) >= rearmDistance {
                    pinchCanCaptureDetent = true
                }

                let crossedFit = (pinchPreviousCandidateU - 1.0) * (candidateU - 1.0) <= 0
                if pinchCanCaptureDetent && (abs(candidateU - 1.0) <= enterThreshold || crossedFit) {
                    // Live magnetic click right into 100.0%
                    pinchLockedInDetent = true
                    pinchDetentEntryGestureScale = gScale
                    pinchCanCaptureDetent = false
                    isCurrentlySnappedToWidth = true
                    snapHaptic.impactOccurred(intensity: 0.90)
                    effectiveScale = fit
                } else {
                    effectiveScale = clampedRaw
                    isCurrentlySnappedToWidth = false
                }
                pinchPreviousCandidateU = candidateU
            }

            // Apply scale, insets, and strictly locked/free contentOffset atomically in the same frame
            canvasView.zoomScale = effectiveScale

            let scaledW = logicalContentSize.width * effectiveScale
            let scaledH = logicalContentSize.height * effectiveScale
            let boundsW = view.bounds.width
            let boundsH = view.bounds.height
            let horizontalInset = max(0, (boundsW - scaledW) * 0.5)
            let topInset = view.safeAreaInsets.top + topChromeClearance
            let bottomInset: CGFloat = 170

            let desiredInset = UIEdgeInsets(top: topInset, left: horizontalInset, bottom: bottomInset, right: horizontalInset)
            if canvasView.contentInset != desiredInset {
                canvasView.contentInset = desiredInset
            }
            canvasView.showsHorizontalScrollIndicator = effectiveScale > fit + 0.005

            let targetOffsetX: CGFloat
            if effectiveScale <= fit + 0.0005 {
                // Strictly vertical-only (horizontally centered) whenever zoom <= 100%
                targetOffsetX = -horizontalInset
                // Keep X doc anchor synced to current finger so crossing above 100% has 0pt jump
                pinchAnchorDocPoint.x = (loc.x + targetOffsetX) / max(0.001, effectiveScale)
            } else {
                let rawOffsetX = pinchAnchorDocPoint.x * effectiveScale - loc.x
                let maxOffsetX = max(0, scaledW - boundsW)
                targetOffsetX = max(0, min(maxOffsetX, rawOffsetX))
            }

            let rawOffsetY = pinchAnchorDocPoint.y * effectiveScale - loc.y
            let minOffsetY = -topInset
            let maxOffsetY = max(minOffsetY, scaledH - boundsH + bottomInset)
            let targetOffsetY = max(minOffsetY, min(maxOffsetY, rawOffsetY))

            canvasView.contentOffset = CGPoint(x: targetOffsetX, y: targetOffsetY)
            syncGPUStageTransform()
            refreshCommandBusState()

        case .ended, .cancelled, .failed:
            guard isHandlingCustomPinch else { return }
            let finalScale = canvasView.zoomScale
            let finalOffset = canvasView.contentOffset
            isHandlingCustomPinch = false

            // Commit final scale so PKCanvasView re-renders razor-sharp Retina vector ink tiles
            canvasView.setZoomScale(finalScale, animated: false)
            updateInsetsAndSyncGPUStage()
            if finalScale <= fit + 0.005 {
                canvasView.contentOffset = CGPoint(x: -canvasView.contentInset.left, y: finalOffset.y)
            } else {
                canvasView.contentOffset = finalOffset
            }
            syncGPUStageTransform()
            canvasView.setNeedsLayout()
            canvasView.setNeedsDisplay()
            documentPaperView.updateLineCrispness(forZoom: finalScale)
            refreshCommandBusState()

        default:
            break
        }
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !isHandlingCustomPinch else { return }
        updateInsetsAndSyncGPUStage()
        refreshCommandBusState()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard !isHandlingCustomPinch else { return }
        updateInsetsAndSyncGPUStage()
        canvasView.setNeedsLayout()
        canvasView.setNeedsDisplay()
        documentPaperView.updateLineCrispness(forZoom: scrollView.zoomScale)
        refreshCommandBusState()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isHandlingCustomPinch else { return }
        // Strictly lock horizontal axis whenever zoom <= 100%
        if scrollView.zoomScale <= fitToWidthZoomScale + 0.005 {
            let lockedX = -scrollView.contentInset.left
            if abs(scrollView.contentOffset.x - lockedX) > 0.5 {
                scrollView.contentOffset.x = lockedX
            }
        }
        syncGPUStageTransform()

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

        if nb.paperConfig.layoutMode == .infiniteVertical,
           !canvasView.drawing.bounds.isEmpty,
           canvasView.drawing.bounds.maxY > firstPage.height - 320 {
            pendingInfiniteExpansion = true
        }

        refreshCommandBusState()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if pendingInfiniteExpansion, let nb = notebook, let firstPage = nb.pages.first, nb.paperConfig.layoutMode == .infiniteVertical {
            pendingInfiniteExpansion = false
            let increment = nb.paperConfig.paperSize.pointSize.height * 0.75
            let drawingMaxY = canvasView.drawing.bounds.isEmpty ? 0 : canvasView.drawing.bounds.maxY
            let targetHeight = max(firstPage.height + increment, drawingMaxY + increment)
            store.expandInfinitePageHeight(notebookID: nb.id, pageID: firstPage.id, newHeight: targetHeight)
            if let refreshed = notebook {
                computeLogicalLayout(for: refreshed, preserveScrollAndZoom: true)
            }
        }

        if commandBus.eraserAutoReturn && (canvasView.tool is PKEraserTool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                if let prevID = self.lastNonEraserItemIdentifier,
                   let picker = self.toolPicker,
                   picker.toolItems.contains(where: { $0.identifier == prevID }) {
                    picker.selectedToolItemIdentifier = prevID
                }
                self.canvasView.tool = self.lastNonEraserTool
                self.canvasView.updateSelectionTapSuppression()
                self.syncToolMetadataToBus()
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            }
        }
        refreshCommandBusState()
    }

    // MARK: - PKToolPickerObserver

    func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
        let isDark = notebook?.paperConfig.isDarkBackground ?? true
        let item = toolPicker.selectedToolItem
        if let inkItem = item as? PKToolPickerInkingItem {
            let ink = inkItem.inkingTool
            canvasView.tool = ink
            lastNonEraserTool = ink
            lastNonEraserItemIdentifier = item.identifier
            let visualHex = DockToolSlot.visualHex(fromPencilKitColor: ink.color, isDarkPaper: isDark)
            let alpha = Double(ink.color.cgColor.alpha)
            commandBus.paletteStore.updateSlotSilently(
                pickerIdentifier: item.identifier,
                colorHex: visualHex,
                width: ink.width,
                opacity: ink.inkType == .marker ? alpha : 1.0
            )
        } else if let eraserItem = item as? PKToolPickerEraserItem {
            let eraser = eraserItem.eraserTool
            canvasView.tool = eraser
        } else if item is PKToolPickerLassoItem {
            let lasso = PKLassoTool()
            canvasView.tool = lasso
            lastNonEraserTool = lasso
            lastNonEraserItemIdentifier = item.identifier
        }
        canvasView.updateSelectionTapSuppression()
        if isActiveTab {
            syncToolMetadataToBus()
        }
    }

    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        updateToolPickerSidebarClearance()
    }

    private func updateToolPickerSidebarClearance() {
        guard isActiveTab, view.bounds.height > 100, let toolPicker else { return }
        let obscured = toolPicker.frameObscured(in: view)
        if !obscured.isNull && !obscured.isEmpty && obscured.minX < 308 && obscured.maxY > view.bounds.height - 160 {
            let needed = max(0, view.bounds.height - obscured.minY + 12)
            if abs(commandBus.toolPickerLeftBottomInset - needed) > 2 {
                commandBus.toolPickerLeftBottomInset = needed
            }
        } else if commandBus.toolPickerLeftBottomInset != 0 {
            commandBus.toolPickerLeftBottomInset = 0
        }
    }

    private func syncToolMetadataToBus() {
        let isDark = notebook?.paperConfig.isDarkBackground ?? true
        let tool = canvasView.tool
        if let ink = tool as? PKInkingTool {
            commandBus.currentToolIsInking = true
            commandBus.currentToolSupportsWidth = true
            commandBus.currentToolWidth = round(ink.width * 10) / 10
            commandBus.currentToolColorHex = DockToolSlot.visualHex(fromPencilKitColor: ink.color, isDarkPaper: isDark)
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
        let isDark = notebook?.paperConfig.isDarkBackground ?? true
        let rounded = max(0.5, round(width * 10) / 10)
        let activeID = toolPicker?.selectedToolItemIdentifier

        if let ink = canvasView.tool as? PKInkingTool {
            let updated = PKInkingTool(ink.inkType, color: ink.color, width: rounded)
            canvasView.tool = updated
            lastNonEraserTool = updated
            if let activeID {
                commandBus.paletteStore.updateSlotSilently(pickerIdentifier: activeID, width: rounded)
                scheduleDebouncedPickerSync(forDarkPaper: isDark, preserveSelectionIdentifier: activeID)
            }
        } else if let eraser = canvasView.tool as? PKEraserTool, eraser.eraserType == .bitmap {
            let updated = PKEraserTool(.bitmap, width: rounded)
            canvasView.tool = updated
            if let activeID {
                commandBus.paletteStore.updateSlotSilently(pickerIdentifier: activeID, width: rounded)
                scheduleDebouncedPickerSync(forDarkPaper: isDark, preserveSelectionIdentifier: activeID)
            }
        }
        syncToolMetadataToBus()
    }

    func applyToolColor(hex: String) {
        let isDark = notebook?.paperConfig.isDarkBackground ?? true
        let activeID = toolPicker?.selectedToolItemIdentifier

        if let ink = canvasView.tool as? PKInkingTool {
            let alpha: CGFloat = ink.inkType == .marker ? max(0.15, ink.color.cgColor.alpha) : 1.0
            let pkColor = DockToolSlot.pencilKitColor(fromVisualHex: hex, alpha: alpha, isDarkPaper: isDark)
            let updated = PKInkingTool(ink.inkType, color: pkColor, width: ink.width)
            canvasView.tool = updated
            lastNonEraserTool = updated
            if let activeID {
                commandBus.paletteStore.updateSlotSilently(pickerIdentifier: activeID, colorHex: hex)
                rebuildToolPicker(forDarkPaper: isDark, preserveSelectionIdentifier: activeID)
            }
        } else if let lastInk = lastNonEraserTool as? PKInkingTool {
            let alpha: CGFloat = lastInk.inkType == .marker ? max(0.15, lastInk.color.cgColor.alpha) : 1.0
            let pkColor = DockToolSlot.pencilKitColor(fromVisualHex: hex, alpha: alpha, isDarkPaper: isDark)
            let updated = PKInkingTool(lastInk.inkType, color: pkColor, width: lastInk.width)
            canvasView.tool = updated
            lastNonEraserTool = updated
            if let targetID = lastNonEraserItemIdentifier {
                commandBus.paletteStore.updateSlotSilently(pickerIdentifier: targetID, colorHex: hex)
                rebuildToolPicker(forDarkPaper: isDark, preserveSelectionIdentifier: targetID)
            }
        }
        syncToolMetadataToBus()
    }

    private func scheduleDebouncedPickerSync(forDarkPaper isDark: Bool, preserveSelectionIdentifier: String) {
        debouncedPickerSyncWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.rebuildToolPicker(forDarkPaper: isDark, preserveSelectionIdentifier: preserveSelectionIdentifier)
        }
        debouncedPickerSyncWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    // MARK: - Actions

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
        for item in items.sorted(by: { $0.zIndex < $1.zIndex }) {
            let src = store.loadImageAsset(filename: item.filename, notebookID: nb.id)
            if let existing = photoViews[item.id] {
                existing.update(item: item, sourceImage: src)
                photosContainerView.bringSubviewToFront(existing)
            } else {
                let pv = InteractivePhotoView(item: item, sourceImage: src)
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
        customPinchGesture.isEnabled = false
    }

    func photoViewDidEndInteractiveGesture(_ view: InteractivePhotoView) {
        canvasView.panGestureRecognizer.isEnabled = true
        customPinchGesture.isEnabled = true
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

    func photoViewDidRequestDuplicate(_ view: InteractivePhotoView) {
        guard let nb = notebook, let firstPage = nb.pages.first,
              let orig = firstPage.images.first(where: { $0.id == view.itemID })
        else { return }
        var updated = firstPage.images
        var copy = orig
        copy.id = UUID()
        copy.x += 22
        copy.y += 22
        copy.zIndex = (updated.map(\.zIndex).max() ?? 0) + 1
        updated.append(copy)
        store.updatePageImages(updated, notebookID: nb.id, pageID: firstPage.id)
        if let refreshedNb = notebook {
            rebuildPhotoViews(for: refreshedNb)
            if let pv = photoViews[copy.id] {
                photoViewDidSelect(pv)
            }
        }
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
