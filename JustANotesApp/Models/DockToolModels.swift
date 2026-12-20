import CoreGraphics
import Foundation
import Observation
import PencilKit
import SwiftUI
import UIKit

enum DockToolKind: String, Codable, CaseIterable, Identifiable {
    case pen
    case monoline
    case fountainPen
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
        case .pen: return "Bolígrafo clásico"
        case .monoline: return "Bolígrafo uniforme"
        case .fountainPen: return "Caligrafía"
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
        case .pen: return "Clásico"
        case .monoline: return "Uniforme"
        case .fountainPen: return "Caligrafía"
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
        case .pen: return "pen"
        case .monoline: return "pencil.tip"
        case .fountainPen: return "scribble.variable"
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

    var inkType: PKInkingTool.InkType? {
        switch self {
        case .pen: return .pen
        case .monoline: return .monoline
        case .fountainPen: return .fountainPen
        case .marker: return .marker
        case .pencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .eraser, .lasso, .ruler: return nil
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .pen: return 0.9
        case .monoline: return 0.6
        case .fountainPen: return 2.4
        case .marker: return 18.0
        case .pencil: return 2.4
        case .crayon: return 8.0
        case .watercolor: return 16.0
        case .eraser: return 16.0
        case .lasso, .ruler: return 0
        }
    }

    var defaultOpacity: Double {
        self == .marker ? 0.45 : 1.0
    }

    var defaultFavoriteColors: [String] {
        switch self {
        case .pen:
            return ["#FFFFFF", "#5AC8FA", "#FF5E62", "#4CD964"]
        case .monoline:
            return ["#FFFFFF", "#5AC8FA", "#FF5E62", "#FFE047"]
        case .fountainPen:
            return ["#FFFFFF", "#FFE047", "#5AC8FA", "#C77DFF"]
        case .marker:
            return ["#FFE047", "#4CD964", "#FF6CA8", "#5AC8FA"]
        default:
            return ["#FFFFFF", "#5AC8FA", "#FF5E62", "#4CD964"]
        }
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
        case .pen: return .pen
        case .monoline: return .monoline
        case .fountainPen: return .fountainPen
        case .marker: return .marker
        case .pencil: return .pencil
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        @unknown default: return .pen
        }
    }
}

/// Represents one tool in Dimension 1 (Apple's native `PKToolPicker`) along with its own
/// Dimension 2 palette of favorite colors (`favoriteColors`) and exact persisted width.
struct DockToolSlot: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: DockToolKind
    /// Currently selected visual hex color for this tool
    var colorHex: String
    /// Dimension-2 quick favorite colors belonging specifically to this tool
    var favoriteColors: [String]
    /// Stroke width in points (exact 0.1 precision)
    var width: CGFloat
    /// Opacity (1.0 for pens, 0.45 for highlighters)
    var opacity: Double
    /// For eraser: true = trazo entero (.vector), false = píxel (.bitmap)
    var eraserIsVector: Bool

    init(
        id: UUID = UUID(),
        kind: DockToolKind,
        colorHex: String? = nil,
        favoriteColors: [String]? = nil,
        width: CGFloat? = nil,
        opacity: Double? = nil,
        eraserIsVector: Bool = true
    ) {
        let favs = (favoriteColors?.isEmpty == false) ? favoriteColors! : kind.defaultFavoriteColors
        self.id = id
        self.kind = kind
        self.favoriteColors = favs
        self.colorHex = colorHex ?? favs.first ?? "#FFFFFF"
        self.width = width ?? kind.defaultWidth
        self.opacity = opacity ?? kind.defaultOpacity
        self.eraserIsVector = eraserIsVector
    }

    /// Converts the user's visual color into PencilKit's light-space color so that when
    /// `PKCanvasView` & `PKToolPicker` render in `.dark` mode (OLED black paper),
    /// white stays white and every custom hex draws 100% accurately without inversion.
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

    func effectivePencilKitWidth() -> CGFloat {
        guard let inkType = kind.inkType else { return max(2.0, width) }
        let valid = inkType.validWidthRange
        return max(valid.lowerBound, min(valid.upperBound, width))
    }

    func makePKInkingTool(forDarkPaper isDarkPaper: Bool, overrideColorHex: String? = nil) -> PKInkingTool? {
        guard let inkType = kind.inkType else { return nil }
        let hex = overrideColorHex ?? colorHex
        let alpha: CGFloat = kind == .marker ? CGFloat(max(0.1, min(1.0, opacity))) : 1.0
        let pkColor = Self.pencilKitColor(fromVisualHex: hex, alpha: alpha, isDarkPaper: isDarkPaper)
        return PKInkingTool(inkType, color: pkColor, width: effectivePencilKitWidth())
    }

    /// Builds a 100% genuine native Apple `PKToolPickerItem` (no duplicate types, no custom identifier bugs)
    /// so drawing, Apple Pencil Pro Squeeze, Double-Tap, Hover, and Liquid Glass work flawlessly.
    func makeToolPickerItem(forDarkPaper isDarkPaper: Bool) -> PKToolPickerItem {
        if let inkType = kind.inkType {
            let alpha: CGFloat = kind == .marker ? CGFloat(max(0.1, min(1.0, opacity))) : 1.0
            let pkColor = Self.pencilKitColor(fromVisualHex: colorHex, alpha: alpha, isDarkPaper: isDarkPaper)
            return PKToolPickerInkingItem(
                type: inkType,
                color: pkColor,
                width: effectivePencilKitWidth()
            )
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
    private static let storageKey = "justanotesapp.dockToolSlots.v2"

    var slots: [DockToolSlot]
    /// Incremented ONLY when the tool list structure/order changes so PKToolPicker rebuilds cleanly.
    var revision: Int = 0

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([DockToolSlot].self, from: data),
           !decoded.isEmpty {
            // Guarantee at most one item per DockToolKind so PencilKit never hits duplicate-type bugs
            var seen: Set<DockToolKind> = []
            let deduped = decoded.filter { seen.insert($0.kind).inserted }
            self.slots = deduped.isEmpty ? Self.defaultSlots() : deduped
        } else {
            self.slots = Self.defaultSlots()
            persist()
        }
    }

    static func defaultSlots() -> [DockToolSlot] {
        [
            DockToolSlot(
                kind: .pen,
                colorHex: "#FFFFFF",
                favoriteColors: ["#FFFFFF", "#5AC8FA", "#FF5E62", "#4CD964"],
                width: 0.9
            ),
            DockToolSlot(
                kind: .monoline,
                colorHex: "#FFFFFF",
                favoriteColors: ["#FFFFFF", "#5AC8FA", "#FF5E62", "#FFE047"],
                width: 0.6
            ),
            DockToolSlot(
                kind: .marker,
                colorHex: "#FFE047",
                favoriteColors: ["#FFE047", "#4CD964", "#FF6CA8", "#5AC8FA"],
                width: 18.0,
                opacity: 0.45
            ),
            DockToolSlot(kind: .lasso),
            DockToolSlot(kind: .eraser, eraserIsVector: true)
        ]
    }

    func slot(forKind kind: DockToolKind) -> DockToolSlot? {
        slots.first { $0.kind == kind }
    }

    func canAdd(kind: DockToolKind) -> Bool {
        !slots.contains { $0.kind == kind }
    }

    @discardableResult
    func addSlot(kind: DockToolKind, isDarkPaper: Bool) -> DockToolSlot? {
        guard canAdd(kind: kind) else { return nil }
        let favs: [String]
        if isDarkPaper {
            favs = kind.defaultFavoriteColors
        } else if kind == .marker {
            favs = ["#FDE047", "#4CD964", "#FF6CA8", "#5AC8FA"]
        } else {
            favs = ["#111111", "#0055D4", "#D70015", "#1B8A3D"]
        }
        let slot = DockToolSlot(kind: kind, colorHex: favs.first, favoriteColors: favs)
        if kind.isInking, let firstUtilityIdx = slots.firstIndex(where: { !$0.kind.isInking }) {
            slots.insert(slot, at: firstUtilityIdx)
        } else {
            slots.append(slot)
        }
        commitStructuralChange()
        return slot
    }

    /// Updates a slot's properties (width, favoriteColors, opacity, eraser mode) and persists.
    /// `needsDockRebuild` should be true only when eraser mode or dock structure changed.
    func updateSlot(_ updated: DockToolSlot, needsDockRebuild: Bool = false) {
        guard let idx = slots.firstIndex(where: { $0.id == updated.id }) else { return }
        slots[idx] = updated
        persist()
        if needsDockRebuild {
            revision += 1
        }
    }

    func updateSlotSilently(kind: DockToolKind, colorHex: String? = nil, width: CGFloat? = nil, opacity: Double? = nil) {
        guard let idx = slots.firstIndex(where: { $0.kind == kind }) else { return }
        if let colorHex { slots[idx].colorHex = colorHex }
        if let width { slots[idx].width = round(width * 10) / 10 }
        if let opacity { slots[idx].opacity = opacity }
        persist()
    }

    func applyWidthToAllPens(_ width: CGFloat) {
        let rounded = round(width * 10) / 10
        for idx in slots.indices where slots[idx].kind.isInking && slots[idx].kind != .marker {
            let range = slots[idx].kind.widthRange
            slots[idx].width = max(range.lowerBound, min(range.upperBound, rounded))
        }
        persist()
    }

    func moveSlots(fromOffsets source: IndexSet, toOffset destination: Int) {
        slots.move(fromOffsets: source, toOffset: destination)
        commitStructuralChange()
    }

    func deleteSlots(atOffsets offsets: IndexSet) {
        guard slots.count > offsets.count else { return }
        slots.remove(atOffsets: offsets)
        commitStructuralChange()
    }

    func deleteSlot(id: UUID) {
        guard slots.count > 1 else { return }
        slots.removeAll { $0.id == id }
        commitStructuralChange()
    }

    func resetToDefaults() {
        slots = Self.defaultSlots()
        commitStructuralChange()
    }

    func makePKToolPickerItems(forDarkPaper isDarkPaper: Bool) -> [PKToolPickerItem] {
        let activeSlots = slots.isEmpty ? Self.defaultSlots() : slots
        return activeSlots.map { $0.makeToolPickerItem(forDarkPaper: isDarkPaper) }
    }

    private func commitStructuralChange() {
        persist()
        revision += 1
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(slots) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
