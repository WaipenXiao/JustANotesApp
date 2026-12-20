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
        let name = NSStringFromSelector(action).lowercased()
        if name.contains("insertspace") || name.contains("spaceabove") {
            return false
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context || builder.system == .main else { return }
        builder.replaceChildren(ofMenu: .standardEdit) { elements in
            elements.filter { element in
                let title = element.title.lowercased()
                if title.contains("insert space") || title.contains("insertar espacio") {
                    return false
                }
                if let cmd = element as? UICommand {
                    let sel = NSStringFromSelector(cmd.action).lowercased()
                    if sel.contains("insertspace") || sel.contains("spaceabove") {
                        return false
                    }
                }
                return true
            }
        }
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
    private static let geometrySnapKey = "justanotesapp.geometrySnapEnabled"
    private static let strokeSmoothingKey = "justanotesapp.strokeSmoothing"

    weak var activeController: NotebookCanvasController?

    var canUndo: Bool = false
    var canRedo: Bool = false

    var zoomPercentage: Int = 100
    var isSnappedToWidth: Bool = true
    var currentPageIndex: Int = 1
    var totalPages: Int = 1

    var activeToolKind: DockToolKind = .pen
    var currentToolWidth: CGFloat = 0.9
    var currentToolColorHex: String = "#FFFFFF"
    var currentToolIsInking: Bool = true
    var currentToolSupportsWidth: Bool = true
    var currentToolLabel: String = "Clásico"
    var currentToolWidthRange: ClosedRange<CGFloat> = 0.5...24.0
    var eraserIsVector: Bool = true
    var isRulerActive: Bool = false

    // Apple Pencil Pro 2-level curved Liquid Glass Squeeze palette state
    var isSqueezePaletteVisible: Bool = false
    var squeezePaletteAnchor: CGPoint = CGPoint(x: 500, y: 400)

    /// Persisted in UserDefaults; enabled by default!
    var eraserAutoReturn: Bool {
        didSet {
            UserDefaults.standard.set(eraserAutoReturn, forKey: Self.eraserAutoReturnKey)
        }
    }

    /// Hold at end of stroke to snap straight lines, circles, ovals, squares, rectangles & triangles (enabled by default).
    var geometrySnapEnabled: Bool {
        didSet {
            UserDefaults.standard.set(geometrySnapEnabled, forKey: Self.geometrySnapKey)
        }
    }

    /// Subtle corner-preserving handwriting smoothing (0.0 = off ... 1.0 = max, default subtle 0.25).
    var strokeSmoothing: Double {
        didSet {
            UserDefaults.standard.set(strokeSmoothing, forKey: Self.strokeSmoothingKey)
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
    var paletteEditorInitialKind: DockToolKind? = nil

    func openPaletteEditor(for kind: DockToolKind? = nil) {
        isSqueezePaletteVisible = false
        paletteEditorInitialKind = kind
        showingPaletteEditor = true
    }

    func syncActiveToolFromSlot(_ slot: DockToolSlot) {
        activeController?.applySlotPropertiesLive(slot)
    }

    func selectTool(kind: DockToolKind, colorHex: String? = nil) {
        activeController?.selectTool(kind: kind, colorHex: colorHex)
    }

    func setEraserMode(isVector: Bool) {
        eraserIsVector = isVector
        paletteStore.updateEraserMode(isVector: isVector)
        activeController?.applyEraserMode(isVector: isVector)
    }

    func toggleRuler() {
        activeController?.toggleRuler()
    }

    func toggleSqueezePalette(at location: CGPoint) {
        if isSqueezePaletteVisible {
            isSqueezePaletteVisible = false
        } else {
            squeezePaletteAnchor = location
            isSqueezePaletteVisible = true
        }
    }

    func dismissSqueezePalette() {
        if isSqueezePaletteVisible {
            isSqueezePaletteVisible = false
        }
    }

    init() {
        if UserDefaults.standard.object(forKey: Self.eraserAutoReturnKey) == nil {
            self.eraserAutoReturn = true
            UserDefaults.standard.set(true, forKey: Self.eraserAutoReturnKey)
        } else {
            self.eraserAutoReturn = UserDefaults.standard.bool(forKey: Self.eraserAutoReturnKey)
        }

        if UserDefaults.standard.object(forKey: Self.geometrySnapKey) == nil {
            self.geometrySnapEnabled = true
            UserDefaults.standard.set(true, forKey: Self.geometrySnapKey)
        } else {
            self.geometrySnapEnabled = UserDefaults.standard.bool(forKey: Self.geometrySnapKey)
        }

        if UserDefaults.standard.object(forKey: Self.strokeSmoothingKey) == nil {
            self.strokeSmoothing = 0.25
            UserDefaults.standard.set(0.25, forKey: Self.strokeSmoothingKey)
        } else {
            self.strokeSmoothing = max(0, min(1, UserDefaults.standard.double(forKey: Self.strokeSmoothingKey)))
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
/// - `canvasView` (`PKCanvasView`, `isOpaque = false`, `backgroundColor = .clear`) handles native Retina vector ink,
///   pressure, tilt, barrel-roll gyroscope, hover shadow, and native Lasso/Eraser, driven directly by our static
///   top Apple Liquid Glass bar + `UIPencilInteraction` Apple Pencil Pro Squeeze & Double-Tap!
final class NotebookCanvasController: UIViewController, PKCanvasViewDelegate, UIPencilInteractionDelegate, InteractivePhotoViewDelegate, UIGestureRecognizerDelegate {
    private(set) var notebookID: UUID
    private let store: LibraryStore
    private let commandBus: CanvasCommandBus

    private let documentStageView = UIView()
    private let documentPaperView: DocumentPaperView
    private let photosContainerView = UIView()
    private let canvasView = JustACanvasView()

    private var photoViews: [UUID: InteractivePhotoView] = [:]
    private var selectedPhotoID: UUID?

    private var isActiveTab: Bool = false
    private var logicalContentSize: CGSize = CGSize(width: 595, height: 842)
    private var pageRects: [CGRect] = []
    private var isApplyingProgrammaticDrawing = false
    private var lastNonEraserKind: DockToolKind = .pen
    private var previousToolKind: DockToolKind = .pen
    private var lastSyncedPaletteRevision: Int = -1
    private var lastAppliedIsDarkPaper: Bool?
    private var lastHoverLocationInView: CGPoint?

    // Unified Drawing Undo/Redo history (supports native ink, smoothed strokes, and snapped geometry seamlessly!)
    private var drawingHistory: [PKDrawing] = [PKDrawing()]
    private var historyIndex: Int = 0
    private let maxHistorySnapshots: Int = 60

    // Hold-to-Snap Geometry state + live GPU-synced CAShapeLayer preview
    private lazy var shapeHoldGesture: ShapeHoldObserverGesture = {
        let g = ShapeHoldObserverGesture(target: nil, action: nil)
        g.delegate = self
        return g
    }()
    private let geometryPreviewLayer: CAShapeLayer = {
        let layer = CAShapeLayer()
        layer.fillColor = UIColor.clear.cgColor
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.isHidden = true
        return layer
    }()
    private var rawStrokeLogicalPoints: [CGPoint] = []
    private var lastHoldAnchorScreenPt: CGPoint = .zero
    private var geometryHoldWorkItem: DispatchWorkItem?
    private var drawingBeforeCurrentStroke: PKDrawing = PKDrawing()
    private var strokeCountBeforeCurrentStroke: Int = 0
    private var isLiveAdjustingGeometry: Bool = false
    private var initialSnappedShape: SnappedShape?
    private var activeSnappedShape: SnappedShape?
    private var geometrySnapTriggerPoint: CGPoint = .zero
    private var wasAtCardinalAngle: Bool = false
    /// Caches the actual PencilKit `PKStrokePoint.size` observed from real user strokes per tool kind+width
    /// so snapped geometry strokes match handwriting thickness 1:1 and never render sub-pixel invisible.
    private var observedStrokeSizes: [String: CGSize] = [:]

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
    private let topChromeClearance: CGFloat = 112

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

        // Live Hold-to-Snap Geometry preview sits right inside GPU-synced `documentStageView` (0ms zoom/pan alignment!)
        documentStageView.layer.addSublayer(geometryPreviewLayer)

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

        // Track Apple Pencil Pro hover location in screen coords so Squeeze always anchors accurately
        let hoverGesture = UIHoverGestureRecognizer(target: self, action: #selector(handlePencilHover(_:)))
        view.addGestureRecognizer(hoverGesture)

        // Native Apple Pencil Pro Squeeze & Double-Tap hardware interaction (NO drifting PKToolPicker!)
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        pencilInteraction.isEnabled = true
        view.addInteraction(pencilInteraction)

        // Replace UIScrollView's built-in pinch with our deterministic pinch handler so we get:
        // 1) Strict vertical-only locking whenever zoom <= 100% (even mid-pinch)
        // 2) Live magnetic 100% detent with haptic click & zero-jump smooth breakaway while pinching
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.addGestureRecognizer(customPinchGesture)

        // Passive 240Hz stylus observer attached to `view` (isolated from canvasView gesture cancellations!)
        setupShapeHoldObserver()
        view.addGestureRecognizer(shapeHoldGesture)

        // Two-finger double tap snaps back to exact 100% width
        let snapTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerDoubleTap))
        snapTap.numberOfTapsRequired = 2
        snapTap.numberOfTouchesRequired = 2
        canvasView.addGestureRecognizer(snapTap)

        loadNotebookContent()
        applyActiveToolToCanvas()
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
        switch gesture.state {
        case .began:
            lastHoverLocationInView = gesture.location(in: view)
            ensurePencilResponderActive()
        case .changed:
            lastHoverLocationInView = gesture.location(in: view)
        default:
            break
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

        if lastSyncedPaletteRevision != paletteRevision {
            lastSyncedPaletteRevision = paletteRevision
            applyActiveToolToCanvas()
        }

        syncInteractionModes()

        if becameActive {
            ensurePencilResponderActive()
            applyActiveToolToCanvas()
        } else if becameInactive {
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
        if !canvasView.isFirstResponder {
            canvasView.becomeFirstResponder()
        }
        canvasView.updateSelectionTapSuppression()
        syncToolMetadataToBus()
        refreshCommandBusState()
    }

    // MARK: - Direct Native PencilKit Tool Control (Static Top Bar + 2-Level Squeeze Arc)

    func selectTool(kind: DockToolKind, colorHex: String? = nil) {
        if kind == .ruler {
            toggleRuler()
            return
        }

        if commandBus.activeToolKind != kind {
            previousToolKind = commandBus.activeToolKind
        }
        if kind != .eraser {
            lastNonEraserKind = kind
        }
        commandBus.activeToolKind = kind

        if let hex = colorHex, kind.isInking {
            commandBus.paletteStore.updateSlotSilently(kind: kind, colorHex: hex)
        }
        applyActiveToolToCanvas()
    }

    func toggleRuler() {
        canvasView.isRulerActive.toggle()
        commandBus.isRulerActive = canvasView.isRulerActive
    }

    func applyEraserMode(isVector: Bool) {
        commandBus.eraserIsVector = isVector
        if commandBus.activeToolKind == .eraser {
            applyActiveToolToCanvas()
        }
    }

    func applySlotPropertiesLive(_ slot: DockToolSlot) {
        if slot.kind == .eraser {
            commandBus.eraserIsVector = slot.eraserIsVector
        }
        if slot.kind == commandBus.activeToolKind {
            applyActiveToolToCanvas()
        }
    }

    private func applyActiveToolToCanvas() {
        let isDark = notebook?.paperConfig.isDarkBackground ?? true
        lastAppliedIsDarkPaper = isDark

        // Ensure activeToolKind still exists in user's palette (fallback gracefully to first non-ruler slot)
        var targetKind = commandBus.activeToolKind
        if targetKind == .ruler || commandBus.paletteStore.slot(forKind: targetKind) == nil {
            targetKind = commandBus.paletteStore.slots.first(where: { $0.kind != .ruler })?.kind ?? .pen
            commandBus.activeToolKind = targetKind
        }

        if let slot = commandBus.paletteStore.slot(forKind: targetKind) {
            if slot.kind == .eraser {
                commandBus.eraserIsVector = slot.eraserIsVector
            }
            canvasView.tool = slot.makePKTool(forDarkPaper: isDark)
        } else {
            let pkColor = DockToolSlot.pencilKitColor(fromVisualHex: "#FFFFFF", alpha: 1.0, isDarkPaper: isDark)
            canvasView.tool = PKInkingTool(.pen, color: pkColor, width: 0.9)
        }

        canvasView.updateSelectionTapSuppression()
        if isActiveTab {
            syncToolMetadataToBus()
        }
    }

    private func toggleEraser() {
        if commandBus.activeToolKind == .eraser {
            selectTool(kind: lastNonEraserKind)
        } else {
            lastNonEraserKind = commandBus.activeToolKind
            selectTool(kind: .eraser)
        }
    }

    private func togglePreviousTool() {
        let target = previousToolKind
        if target != commandBus.activeToolKind && target != .ruler {
            selectTool(kind: target)
        } else {
            toggleEraser()
        }
    }

    // MARK: - UIPencilInteractionDelegate (Real Apple Pencil Pro Squeeze & Double-Tap)

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard isActiveTab, squeeze.phase == .ended else { return }
        let preferred = UIPencilInteraction.preferredSqueezeAction
        guard preferred != .ignore else { return }

        switch preferred {
        case .switchEraser:
            toggleEraser()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .switchPrevious:
            togglePreviousTool()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        default:
            let location = squeeze.hoverPose?.location
                ?? lastHoverLocationInView
                ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.78)
            commandBus.toggleSqueezePalette(at: location)
        }
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard isActiveTab else { return }
        switch UIPencilInteraction.preferredTapAction {
        case .ignore:
            return
        case .switchEraser:
            toggleEraser()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .switchPrevious:
            togglePreviousTool()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .showColorPalette, .showInkAttributes, .showContextualPalette:
            let location = tap.hoverPose?.location
                ?? lastHoverLocationInView
                ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.75)
            commandBus.toggleSqueezePalette(at: location)
        default:
            toggleEraser()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    func syncInteractionModes() {
        canvasView.pinchGestureRecognizer?.isEnabled = false
        canvasView.drawOverPhotosMode = commandBus.drawOverPhotosMode
        canvasView.drawingGestureRecognizer.isEnabled = commandBus.drawOverPhotosMode
        canvasView.drawingPolicy = commandBus.allowFingerDrawing ? .anyInput : .pencilOnly
        shapeHoldGesture.acceptFingerTouches = commandBus.allowFingerDrawing
        shapeHoldGesture.isEnabled = commandBus.drawOverPhotosMode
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
        if let appliedDark = lastAppliedIsDarkPaper, appliedDark != isDark {
            applyActiveToolToCanvas()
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
        drawingHistory = [loadedDrawing]
        historyIndex = 0
        strokeCountBeforeCurrentStroke = loadedDrawing.strokes.count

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
        if gestureRecognizer === shapeHoldGesture || otherGestureRecognizer === shapeHoldGesture {
            return true
        }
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
            // - Captures cleanly when approaching within ±3.6% OR crossing 100% in a fast pinch frame
            // - Holds with clear, tactile resistance across ±11.2% finger travel so hitting 100% feels unmistakable
            // - Releases continuously from exact 1.000 (0% jump) once user pushes past ±11.2%
            let enterThreshold: CGFloat = 0.036
            let breakawayRatio: CGFloat = 0.112
            let rearmDistance: CGFloat = 0.060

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
                    snapHaptic.impactOccurred(intensity: 0.95)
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

    // MARK: - Hold-to-Snap Geometry Engine

    private func setupShapeHoldObserver() {
        shapeHoldGesture.onTouchBegan = { [weak self] touch in
            guard let self else { return }
            self.geometryHoldWorkItem?.cancel()
            self.isLiveAdjustingGeometry = false
            self.initialSnappedShape = nil
            self.activeSnappedShape = nil
            self.hideGeometryPreview()

            let logicalPt = self.logicalPoint(from: touch)
            let screenPt = touch.location(in: self.view)
            self.rawStrokeLogicalPoints = [logicalPt]
            self.lastHoldAnchorScreenPt = screenPt
            self.drawingBeforeCurrentStroke = self.canvasView.drawing
            self.strokeCountBeforeCurrentStroke = self.canvasView.drawing.strokes.count
        }

        shapeHoldGesture.onTouchMoved = { [weak self] touch in
            guard let self else { return }
            let logicalPt = self.logicalPoint(from: touch)
            let screenPt = touch.location(in: self.view)

            if self.isLiveAdjustingGeometry, let initial = self.initialSnappedShape {
                let (updated, hitCardinal) = initial.adjusted(to: logicalPt, from: self.geometrySnapTriggerPoint)
                self.activeSnappedShape = updated
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.geometryPreviewLayer.path = updated.cgPath()
                CATransaction.commit()

                if hitCardinal && !self.wasAtCardinalAngle {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.45)
                }
                self.wasAtCardinalAngle = hitCardinal
                return
            }

            if let last = self.rawStrokeLogicalPoints.last {
                if hypot(logicalPt.x - last.x, logicalPt.y - last.y) >= 1.5 {
                    self.rawStrokeLogicalPoints.append(logicalPt)
                }
            } else {
                self.rawStrokeLogicalPoints.append(logicalPt)
            }

            guard self.commandBus.geometrySnapEnabled,
                  self.commandBus.activeToolKind.isInking,
                  self.commandBus.drawOverPhotosMode
            else { return }

            let moveDist = hypot(screenPt.x - self.lastHoldAnchorScreenPt.x, screenPt.y - self.lastHoldAnchorScreenPt.y)
            if moveDist > 5.0 {
                self.lastHoldAnchorScreenPt = screenPt
                self.scheduleGeometryHoldCheck()
            } else if self.geometryHoldWorkItem == nil && self.rawStrokeLogicalPoints.count >= 6 {
                self.scheduleGeometryHoldCheck()
            }
        }

        shapeHoldGesture.onTouchEnded = { [weak self] _ in
            guard let self else { return }
            self.geometryHoldWorkItem?.cancel()
            self.geometryHoldWorkItem = nil

            guard self.isLiveAdjustingGeometry, let finalShape = self.activeSnappedShape else {
                self.hideGeometryPreview()
                return
            }

            self.hideGeometryPreview()
            self.isLiveAdjustingGeometry = false
            self.initialSnappedShape = nil
            self.activeSnappedShape = nil

            if let inkTool = self.canvasView.tool as? PKInkingTool {
                let pointSize = self.resolvedGeometryStrokeSize(for: inkTool)
                let stroke = finalShape.makePKStroke(ink: inkTool.ink, pointSize: pointSize)
                var updatedDrawing = self.drawingBeforeCurrentStroke
                updatedDrawing.strokes.append(stroke)
                self.isApplyingProgrammaticDrawing = true
                self.canvasView.drawing = updatedDrawing
                self.canvasView.setNeedsDisplay()
                self.isApplyingProgrammaticDrawing = false
                self.strokeCountBeforeCurrentStroke = updatedDrawing.strokes.count
                self.recordDrawingSnapshot(updatedDrawing)
                self.checkInfiniteExpansionAfterCommit()
            }

            // Re-enable PencilKit drawing on the next runloop tick after the lifted touch finishes
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.canvasView.drawingGestureRecognizer.isEnabled = self.commandBus.drawOverPhotosMode
            }
        }

        shapeHoldGesture.onTouchCancelled = { [weak self] in
            guard let self else { return }
            self.geometryHoldWorkItem?.cancel()
            self.geometryHoldWorkItem = nil
            self.isLiveAdjustingGeometry = false
            self.initialSnappedShape = nil
            self.activeSnappedShape = nil
            self.hideGeometryPreview()
            self.canvasView.drawingGestureRecognizer.isEnabled = self.commandBus.drawOverPhotosMode
        }
    }

    private func logicalPoint(from touch: UITouch) -> CGPoint {
        let z = max(0.05, canvasView.zoomScale)
        let ptInCanvas = touch.location(in: canvasView)
        return CGPoint(x: ptInCanvas.x / z, y: ptInCanvas.y / z)
    }

    private func scheduleGeometryHoldCheck() {
        geometryHoldWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.tryActivateGeometrySnap()
        }
        geometryHoldWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: item)
    }

    private func tryActivateGeometrySnap() {
        guard !isLiveAdjustingGeometry,
              commandBus.geometrySnapEnabled,
              commandBus.activeToolKind.isInking,
              commandBus.drawOverPhotosMode,
              let recognized = GeometrySnapEngine.recognize(points: rawStrokeLogicalPoints)
        else { return }

        isLiveAdjustingGeometry = true
        initialSnappedShape = recognized
        activeSnappedShape = recognized
        geometrySnapTriggerPoint = rawStrokeLogicalPoints.last ?? .zero
        wasAtCardinalAngle = false

        // Abort the raw in-progress PencilKit stroke cleanly and keep drawing disabled until Pencil lifts
        // so live resizing never creates stray ink strokes.
        canvasView.drawingGestureRecognizer.isEnabled = false

        if canvasView.drawing.strokes.count != strokeCountBeforeCurrentStroke {
            isApplyingProgrammaticDrawing = true
            canvasView.drawing = drawingBeforeCurrentStroke
            isApplyingProgrammaticDrawing = false
        }

        // Render live vector preview inside GPU-synced `documentStageView` matching exact active ink color & real stroke width
        let slot = commandBus.paletteStore.slot(forKind: commandBus.activeToolKind)
        let alpha: CGFloat = (slot?.kind == .marker) ? CGFloat(slot?.opacity ?? 0.45) : 1.0
        let visualColor = UIColor(hex: commandBus.currentToolColorHex, alpha: alpha)
        let previewWidth: CGFloat
        if let ink = canvasView.tool as? PKInkingTool {
            previewWidth = resolvedGeometryStrokeSize(for: ink).width
        } else {
            previewWidth = max(2.6, commandBus.currentToolWidth)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        geometryPreviewLayer.strokeColor = visualColor.cgColor
        geometryPreviewLayer.lineWidth = previewWidth
        geometryPreviewLayer.path = recognized.cgPath()
        geometryPreviewLayer.isHidden = false
        CATransaction.commit()

        UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.85)
    }

    private func strokeSizeCacheKey(kind: DockToolKind, width: CGFloat) -> String {
        "\(kind.rawValue)-\(Int(round(width * 10)))"
    }

    private func resolvedGeometryStrokeSize(for inkTool: PKInkingTool) -> CGSize {
        let kind = DockToolKind.from(inkType: inkTool.inkType)
        let key = strokeSizeCacheKey(kind: kind, width: commandBus.currentToolWidth)
        if let cached = observedStrokeSizes[key] {
            return CGSize(width: max(2.4, cached.width), height: max(2.4, cached.height))
        }
        // Calibrated safe defaults matching PencilKit's real rendered stroke point sizes
        let fallback: CGFloat
        switch kind {
        case .marker, .watercolor:
            fallback = max(8.0, inkTool.width)
        case .crayon:
            fallback = max(5.0, inkTool.width)
        default:
            fallback = max(2.8, inkTool.width * 1.9)
        }
        return CGSize(width: fallback, height: fallback)
    }

    private func hideGeometryPreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        geometryPreviewLayer.isHidden = true
        geometryPreviewLayer.path = nil
        CATransaction.commit()
    }

    private func recordDrawingSnapshot(_ drawing: PKDrawing) {
        if historyIndex < drawingHistory.count - 1 {
            drawingHistory.removeSubrange((historyIndex + 1)...)
        }
        drawingHistory.append(drawing)
        if drawingHistory.count > maxHistorySnapshots {
            drawingHistory.removeFirst()
        }
        historyIndex = drawingHistory.count - 1

        if let nb = notebook, let firstPage = nb.pages.first {
            store.saveDrawing(drawing, notebookID: nb.id, pageID: firstPage.id)
        }
        refreshCommandBusState()
    }

    private func checkInfiniteExpansionAfterCommit() {
        guard let nb = notebook, let firstPage = nb.pages.first, nb.paperConfig.layoutMode == .infiniteVertical else { return }
        if !canvasView.drawing.bounds.isEmpty && canvasView.drawing.bounds.maxY > firstPage.height - 320 {
            let increment = nb.paperConfig.paperSize.pointSize.height * 0.75
            let targetHeight = max(firstPage.height + increment, canvasView.drawing.bounds.maxY + increment)
            store.expandInfinitePageHeight(notebookID: nb.id, pageID: firstPage.id, newHeight: targetHeight)
            if let refreshed = notebook {
                computeLogicalLayout(for: refreshed, preserveScrollAndZoom: true)
            }
        }
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        commandBus.dismissSqueezePalette()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingProgrammaticDrawing, !isLiveAdjustingGeometry, let nb = notebook, let firstPage = nb.pages.first else { return }

        var finalDrawing = canvasView.drawing

        // Record real observed PencilKit stroke point size so snapped geometry matches handwriting thickness 1:1
        if commandBus.activeToolKind.isInking,
           finalDrawing.strokes.count == strokeCountBeforeCurrentStroke + 1,
           let lastStroke = finalDrawing.strokes.last {
            let pts = Array(lastStroke.path)
            if !pts.isEmpty {
                let midSize = pts[pts.count / 2].size
                if midSize.width >= 1.0 && midSize.height >= 1.0 {
                    let key = strokeSizeCacheKey(kind: commandBus.activeToolKind, width: commandBus.currentToolWidth)
                    observedStrokeSizes[key] = midSize
                }
            }
        }

        // Apply subtle corner-preserving handwriting smoothing to newly completed inking strokes
        if commandBus.activeToolKind.isInking,
           commandBus.strokeSmoothing > 0.01,
           finalDrawing.strokes.count == strokeCountBeforeCurrentStroke + 1,
           let lastStroke = finalDrawing.strokes.last {
            let smoothed = StrokeSmoother.smooth(lastStroke, amount: commandBus.strokeSmoothing)
            var updatedStrokes = finalDrawing.strokes
            updatedStrokes[updatedStrokes.count - 1] = smoothed
            finalDrawing = PKDrawing(strokes: updatedStrokes)

            isApplyingProgrammaticDrawing = true
            canvasView.drawing = finalDrawing
            isApplyingProgrammaticDrawing = false
        }

        strokeCountBeforeCurrentStroke = finalDrawing.strokes.count
        recordDrawingSnapshot(finalDrawing)

        if nb.paperConfig.layoutMode == .infiniteVertical,
           !finalDrawing.bounds.isEmpty,
           finalDrawing.bounds.maxY > firstPage.height - 320 {
            pendingInfiniteExpansion = true
        }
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

        if commandBus.eraserAutoReturn && commandBus.activeToolKind == .eraser {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                self.selectTool(kind: self.lastNonEraserKind)
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            }
        }
        refreshCommandBusState()
    }

    private func syncToolMetadataToBus() {
        let kind = commandBus.activeToolKind
        if let slot = commandBus.paletteStore.slot(forKind: kind) {
            if slot.kind.isInking {
                commandBus.currentToolIsInking = true
                commandBus.currentToolSupportsWidth = true
                commandBus.currentToolWidth = round(slot.width * 10) / 10
                commandBus.currentToolColorHex = slot.colorHex
                commandBus.currentToolLabel = slot.kind.displayName
                commandBus.currentToolWidthRange = slot.kind.widthRange
            } else if slot.kind == .eraser {
                commandBus.currentToolIsInking = false
                commandBus.eraserIsVector = slot.eraserIsVector
                commandBus.currentToolLabel = slot.eraserIsVector ? "Goma trazo" : "Goma píxel"
                commandBus.currentToolSupportsWidth = !slot.eraserIsVector
                commandBus.currentToolWidth = round(slot.width * 10) / 10
                commandBus.currentToolWidthRange = 2.0...80.0
            } else {
                commandBus.currentToolIsInking = false
                commandBus.currentToolSupportsWidth = false
                commandBus.currentToolLabel = slot.kind.displayName
            }
        }
        commandBus.isRulerActive = canvasView.isRulerActive
    }

    func applyPreciseToolWidth(_ width: CGFloat) {
        let rounded = max(0.5, round(width * 10) / 10)
        let kind = commandBus.activeToolKind
        if kind.isInking || (kind == .eraser && !commandBus.eraserIsVector) {
            commandBus.paletteStore.updateSlotSilently(kind: kind, width: rounded)
            applyActiveToolToCanvas()
        }
    }

    func applyToolColor(hex: String) {
        let targetKind: DockToolKind = commandBus.activeToolKind.isInking ? commandBus.activeToolKind : lastNonEraserKind
        guard targetKind.isInking else { return }
        selectTool(kind: targetKind, colorHex: hex)
    }

    // MARK: - Actions

    func performUndo() {
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        let target = drawingHistory[historyIndex]
        isApplyingProgrammaticDrawing = true
        canvasView.drawing = target
        isApplyingProgrammaticDrawing = false
        strokeCountBeforeCurrentStroke = target.strokes.count
        if let nb = notebook, let firstPage = nb.pages.first {
            store.saveDrawing(target, notebookID: nb.id, pageID: firstPage.id)
        }
        refreshCommandBusState()
    }

    func performRedo() {
        guard historyIndex < drawingHistory.count - 1 else { return }
        historyIndex += 1
        let target = drawingHistory[historyIndex]
        isApplyingProgrammaticDrawing = true
        canvasView.drawing = target
        isApplyingProgrammaticDrawing = false
        strokeCountBeforeCurrentStroke = target.strokes.count
        if let nb = notebook, let firstPage = nb.pages.first {
            store.saveDrawing(target, notebookID: nb.id, pageID: firstPage.id)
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
        commandBus.canUndo = historyIndex > 0
        commandBus.canRedo = historyIndex < drawingHistory.count - 1
        let fit = fitToWidthZoomScale
        commandBus.zoomPercentage = max(10, Int(round((canvasView.zoomScale / max(0.001, fit)) * 100)))
        commandBus.isSnappedToWidth = isCurrentlySnappedToWidth
        commandBus.totalPages = max(1, pageRects.count)
    }
}
