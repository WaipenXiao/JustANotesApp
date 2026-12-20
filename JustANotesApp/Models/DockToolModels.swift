import CoreGraphics
import Foundation
import Observation
import PencilKit
import SwiftUI
import UIKit

enum DockToolKind: String, Codable, CaseIterable, Identifiable {
    case monoline
    case fountainPen
    case pen
    case marker
    case pencil
    case crayon
    case watercolor
    case eraser
    case lasso
    case ruler

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .monoline: return "Bolígrafo uniforme"
        case .fountainPen: return "Caligrafía"
        case .pen: return "Bolígrafo clásico"
        case .marker: return "Subrayador"
        case .pencil: return "Lápiz"
        case .crayon: return "Cera"
        case .watercolor: return "Acuarela"
        case .eraser: return "Goma"
        case .lasso: return "Lazo libre"
        case .ruler: return "Regla"
        }
    }

    var shortName: String {
        switch self {
        case .monoline: return "Uniforme"
        case .fountainPen: return "Caligrafía"
        case .pen: return "Bolígrafo"
        case .marker: return "Subrayador"
        case .pencil: return "Lápiz"
        case .crayon: return "Cera"
        case .watercolor: return "Acuarela"
        case .eraser: return "Goma"
        case .lasso: return "Lazo"
        case .ruler: return "Regla"
        }
    }

    var systemImage: String {
        switch self {
        case .monoline: return "pencil.tip"
        case .fountainPen: return "scribble.variable"
        case .pen: return "pen"
        case .marker: return "highlighter"
        case .pencil: return "pencil"
        case .crayon: return "pencil.and.scribble"
        case .watercolor: return "paintbrush.pointed"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .ruler: return "ruler"
        }
    }

    var isInking: Bool {
        inkType != nil
    }

    /// Utility tools (`eraser`, `lasso`, `ruler`) use Apple's built-in tool identifiers,
    /// so at most one instance of each should appear in a PKToolPicker.
    var allowsMultipleInstances: Bool {
        isInking
    }

    var inkType: PKInkingTool.InkType? {
        switch self {
        case .monoline: return .monoline
        case .fountainPen: return .fountainPen
        case .pen: return .pen
        case .marker: return .marker
        case .pencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .eraser, .lasso, .ruler: return nil
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .monoline: return 2.0
        case .fountainPen: return 2.8
        case .pen: return 2.4
        case .marker: return 18.0
        case .pencil: return 3.0
        case .crayon: return 8.0
        case .watercolor: return 16.0
        case .eraser: return 16.0
        case .lasso, .ruler: return 0
        }
    }

    var defaultOpacity: Double {
        self == .marker ? 0.45 : 1.0
    }

    var widthRange: ClosedRange<CGFloat> {
        switch self {
        case .monoline, .pen, .pencil: return 0.5...24.0
        case .fountainPen: return 0.5...30.0
        case .marker: return 4.0...50.0
        case .crayon: return 2.0...40.0
        case .watercolor: return 4.0...60.0
        case .eraser: return 2.0...80.0
        case .lasso, .ruler: return 1.0...1.0
        }
    }

    static func from(inkType: PKInkingTool.InkType) -> DockToolKind {
        switch inkType {
        case .monoline: return .monoline
        case .fountainPen: return .fountainPen
        case .pen: return .pen
        case .marker: return .marker
        case .pencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        @unknown default: return .monoline
        }
    }
}

struct DockToolSlot: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: DockToolKind
    var colorHex: String
    var width: CGFloat
    var opacity: Double
    var eraserIsVector: Bool

    init(
        id: UUID = UUID(),
        kind: DockToolKind,
        colorHex: String = "#FFFFFF",
        width: CGFloat? = nil,
        opacity: Double? = nil,
        eraserIsVector: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.colorHex = colorHex
        self.width = width ?? kind.defaultWidth
        self.opacity = opacity ?? kind.defaultOpacity
        self.eraserIsVector = eraserIsVector
    }

    var pickerIdentifier: String {
        "justanotes.custom.\(id.uuidString)"
    }

    /// Converts the user's visual color into PencilKit's light-space color so that when
    /// `PKCanvasView` renders in `.dark` mode (OLED black paper), white stays white
    /// and every custom hex draws 100% accurately without dark-mode inversion.
    static func pencilKitColor(fromVisualHex hex: String, alpha: CGFloat, isDarkPaper: Bool) -> UIColor {
        let visual = UIColor(hex: hex, alpha: alpha)
        if isDarkPaper {
            return PKInkingTool.convertColor(visual, from: .dark, to: .light)
        }
        return visual
    }

    /// Inverse of `pencilKitColor(fromVisualHex:...)`: converts a `PKInkingTool.color` back into
    /// the actual on-screen hex color shown to the user.
    static func visualHex(fromPencilKitColor color: UIColor, isDarkPaper: Bool) -> String {
        let visual = isDarkPaper
            ? PKInkingTool.convertColor(color, from: .light, to: .dark)
            : color
        return visual.hexString
    }

    /// Real PencilKit inking tool applied to `PKCanvasView` whenever this custom slot is selected.
    func makePKInkingTool(forDarkPaper isDarkPaper: Bool) -> PKInkingTool? {
        guard let inkType = kind.inkType else { return nil }
        let alpha: CGFloat = kind == .marker ? CGFloat(max(0.1, min(1.0, opacity))) : 1.0
        let pkColor = Self.pencilKitColor(fromVisualHex: colorHex, alpha: alpha, isDarkPaper: isDarkPaper)
        let valid = inkType.validWidthRange
        let effectiveWidth = max(valid.lowerBound, min(valid.upperBound, width))
        return PKInkingTool(inkType, color: pkColor, width: effectiveWidth)
    }

    /// Builds a `PKToolPickerCustomItem` for every inking slot (guarantees 100% independent colors
    /// across multiple pens of the same type, full support in Apple Pencil Pro Squeeze, and zero
    /// PencilKit duplicate-type/autosave bugs), while keeping native Eraser, Lasso, and Ruler items.
    func makeToolPickerItem(forDarkPaper isDarkPaper: Bool) -> PKToolPickerItem {
        if kind.isInking {
            let visualColor = UIColor(hex: colorHex)
            var config = PKToolPickerCustomItem.Configuration(
                identifier: pickerIdentifier,
                name: kind.displayName
            )
            config.allowsColorSelection = false
            config.defaultColor = visualColor
            config.defaultWidth = width
            let toolKind = kind
            config.imageProvider = { _ in
                DockToolRenderer.renderToolImage(kind: toolKind, color: visualColor)
            }
            return PKToolPickerCustomItem(configuration: config)
        }

        switch kind {
        case .eraser:
            if eraserIsVector {
                return PKToolPickerEraserItem(type: .vector)
            } else {
                return PKToolPickerEraserItem(type: .bitmap, width: max(2.0, width))
            }
        case .lasso:
            return PKToolPickerLassoItem()
        case .ruler:
            return PKToolPickerRulerItem()
        default:
            return PKToolPickerLassoItem()
        }
    }
}

@Observable
final class ToolPaletteStore {
    private static let storageKey = "justanotesapp.dockToolSlots.v1"

    var slots: [DockToolSlot]
    /// Incremented whenever the palette structure/order/slots are edited by the user so all open tabs rebuild PKToolPicker.
    var revision: Int = 0

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([DockToolSlot].self, from: data),
           !decoded.isEmpty {
            self.slots = decoded
        } else {
            self.slots = Self.defaultSlots()
            persist()
        }
    }

    static func defaultSlots() -> [DockToolSlot] {
        [
            DockToolSlot(kind: .monoline, colorHex: "#FFFFFF", width: 2.0),
            DockToolSlot(kind: .monoline, colorHex: "#5AC8FA", width: 2.0),
            DockToolSlot(kind: .monoline, colorHex: "#FF5E62", width: 2.0),
            DockToolSlot(kind: .fountainPen, colorHex: "#4CD964", width: 2.8),
            DockToolSlot(kind: .marker, colorHex: "#FFE047", width: 18.0, opacity: 0.45),
            DockToolSlot(kind: .eraser, eraserIsVector: true),
            DockToolSlot(kind: .lasso)
        ]
    }

    func canAdd(kind: DockToolKind) -> Bool {
        if kind.allowsMultipleInstances { return true }
        return !slots.contains(where: { $0.kind == kind })
    }

    @discardableResult
    func addSlot(kind: DockToolKind, isDarkPaper: Bool) -> DockToolSlot? {
        guard canAdd(kind: kind) else { return nil }
        let defaultHex: String
        if kind == .marker {
            defaultHex = isDarkPaper ? "#FFE047" : "#FDE047"
        } else {
            // Cycle nicely through curated presets so newly added pens stand out immediately
            let inkCount = slots.filter { $0.kind.isInking }.count
            let preset = PenColorPreset.defaults[inkCount % PenColorPreset.defaults.count]
            defaultHex = preset.hex(forDarkBackground: isDarkPaper)
        }
        let slot = DockToolSlot(kind: kind, colorHex: defaultHex)
        // Insert new pens before utility tools (eraser/lasso/ruler) if possible for a clean dock layout
        if kind.isInking, let firstUtilityIdx = slots.firstIndex(where: { !$0.kind.isInking }) {
            slots.insert(slot, at: firstUtilityIdx)
        } else {
            slots.append(slot)
        }
        commitChange()
        return slot
    }

    @discardableResult
    func duplicateSlot(id: UUID) -> DockToolSlot? {
        guard let idx = slots.firstIndex(where: { $0.id == id }) else { return nil }
        let original = slots[idx]
        guard original.kind.allowsMultipleInstances else { return nil }
        var copy = original
        copy.id = UUID()
        slots.insert(copy, at: idx + 1)
        commitChange()
        return copy
    }

    func updateSlot(_ updated: DockToolSlot) {
        guard let idx = slots.firstIndex(where: { $0.id == updated.id }) else { return }
        slots[idx] = updated
        commitChange()
    }

    /// Updates a slot's persisted properties (e.g., when tweaking width or color from Apple's dock or PrecisePenPopover)
    /// without bumping `revision` to avoid unnecessary dock rebuilds.
    func updateSlotSilently(pickerIdentifier: String, colorHex: String? = nil, width: CGFloat? = nil, opacity: Double? = nil, eraserIsVector: Bool? = nil) {
        guard let idx = slots.firstIndex(where: { $0.pickerIdentifier == pickerIdentifier }) else { return }
        if let colorHex { slots[idx].colorHex = colorHex }
        if let width { slots[idx].width = round(width * 10) / 10 }
        if let opacity { slots[idx].opacity = opacity }
        if let eraserIsVector { slots[idx].eraserIsVector = eraserIsVector }
        persist()
    }

    func moveSlots(fromOffsets source: IndexSet, toOffset destination: Int) {
        slots.move(fromOffsets: source, toOffset: destination)
        commitChange()
    }

    func deleteSlots(atOffsets offsets: IndexSet) {
        guard slots.count > offsets.count else { return }
        slots.remove(atOffsets: offsets)
        commitChange()
    }

    func deleteSlot(id: UUID) {
        guard slots.count > 1 else { return }
        slots.removeAll { $0.id == id }
        commitChange()
    }

    func slot(forPickerIdentifier identifier: String) -> DockToolSlot? {
        slots.first { $0.pickerIdentifier == identifier }
    }

    func applyWidthToAllInkingSlots(_ width: CGFloat) {
        let rounded = round(width * 10) / 10
        for idx in slots.indices where slots[idx].kind.isInking && slots[idx].kind != .marker {
            let range = slots[idx].kind.widthRange
            slots[idx].width = max(range.lowerBound, min(range.upperBound, rounded))
        }
        commitChange()
    }

    func resetToDefaults() {
        slots = Self.defaultSlots()
        commitChange()
    }

    func makePKToolPickerItems(forDarkPaper isDarkPaper: Bool) -> [PKToolPickerItem] {
        let activeSlots = slots.isEmpty ? Self.defaultSlots() : slots
        return activeSlots.map { $0.makeToolPickerItem(forDarkPaper: isDarkPaper) }
    }

    private func commitChange() {
        persist()
        revision += 1
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(slots) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
