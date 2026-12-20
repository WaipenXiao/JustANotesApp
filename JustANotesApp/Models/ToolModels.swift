import Foundation
import Observation
import PencilKit
import SwiftUI
import UIKit

enum DrawingToolKind: String, CaseIterable, Identifiable {
    case monoline
    case calligraphy
    case highlighter
    case eraser
    case lasso

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .monoline: return "Bolígrafo uniforme"
        case .calligraphy: return "Caligrafía"
        case .highlighter: return "Subrayador"
        case .eraser: return "Goma"
        case .lasso: return "Lazo libre"
        }
    }

    var shortName: String {
        switch self {
        case .monoline: return "Uniforme"
        case .calligraphy: return "Caligrafía"
        case .highlighter: return "Subrayar"
        case .eraser: return "Goma"
        case .lasso: return "Lazo"
        }
    }

    var systemImage: String {
        switch self {
        case .monoline: return "pencil.tip"
        case .calligraphy: return "scribble.variable"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        }
    }

    var isInkingTool: Bool {
        switch self {
        case .monoline, .calligraphy, .highlighter: return true
        case .eraser, .lasso: return false
        }
    }
}

enum EraserKind: String, CaseIterable, Identifiable {
    case pixel
    case stroke

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pixel: return "Específico (píxel)"
        case .stroke: return "Trazo entero"
        }
    }

    var systemImage: String {
        switch self {
        case .pixel: return "eraser"
        case .stroke: return "eraser.line.dashed"
        }
    }
}

enum ColorPalettePreference: String, CaseIterable, Identifiable {
    case auto
    case darkOLED
    case lightPaper

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Automática"
        case .darkOLED: return "Fondo negro"
        case .lightPaper: return "Fondo blanco"
        }
    }
}

struct PenColorPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let lightPaperHex: String
    let darkOLEDHex: String

    func hex(forDarkBackground isDark: Bool) -> String {
        isDark ? darkOLEDHex : lightPaperHex
    }

    static let defaults: [PenColorPreset] = [
        PenColorPreset(id: "ink", name: "Negro / Blanco", lightPaperHex: "#111111", darkOLEDHex: "#FFFFFF"),
        PenColorPreset(id: "blue", name: "Azul", lightPaperHex: "#0055D4", darkOLEDHex: "#5AC8FA"),
        PenColorPreset(id: "red", name: "Rojo", lightPaperHex: "#D70015", darkOLEDHex: "#FF5E62"),
        PenColorPreset(id: "green", name: "Verde", lightPaperHex: "#1B8A3D", darkOLEDHex: "#4CD964"),
        PenColorPreset(id: "yellow", name: "Amarillo", lightPaperHex: "#C78B00", darkOLEDHex: "#FFE047"),
        PenColorPreset(id: "orange", name: "Naranja", lightPaperHex: "#D95D00", darkOLEDHex: "#FF9F38"),
        PenColorPreset(id: "pink", name: "Rosa", lightPaperHex: "#D11D6D", darkOLEDHex: "#FF6CA8"),
        PenColorPreset(id: "purple", name: "Morado", lightPaperHex: "#7A28CB", darkOLEDHex: "#C77DFF")
    ]
}

@Observable
final class ToolState {
    var activeTool: DrawingToolKind = .monoline
    var previousNonEraserTool: DrawingToolKind = .monoline

    // Independent colors for pen vs highlighter so highlighter doesn't overwrite pen ink color.
    var penColorHex: String = "#FFFFFF"
    var highlighterColorHex: String = "#FFE047"
    var palettePreference: ColorPalettePreference = .auto

    // Stroke widths (pt)
    var monolineWidth: CGFloat = 2.6
    var calligraphyWidth: CGFloat = 4.2
    var highlighterWidth: CGFloat = 18.0
    var pixelEraserWidth: CGFloat = 16.0

    // Eraser behavior
    var eraserKind: EraserKind = .stroke
    var eraserAutoReturn: Bool = false

    // Photos & Pencil interaction modes
    /// When enabled, touching over a photo draws on top instead of selecting the photo.
    var drawOverPhotosMode: Bool = true
    /// Optional fallback for drawing with finger when Pencil isn't in hand (default: Pencil Pro only).
    var allowFingerDrawing: Bool = false

    // Toolbar UI state
    var isToolbarCollapsed: Bool = false

    // Track last background polarity to adapt primary ink color nicely when switching light <-> OLED black
    private var lastBackgroundWasDark: Bool?

    var currentColorHex: String {
        get { activeTool == .highlighter ? highlighterColorHex : penColorHex }
        set {
            if activeTool == .highlighter {
                highlighterColorHex = newValue
            } else {
                penColorHex = newValue
            }
        }
    }

    var currentWidth: CGFloat {
        get {
            switch activeTool {
            case .monoline: return monolineWidth
            case .calligraphy: return calligraphyWidth
            case .highlighter: return highlighterWidth
            case .eraser: return pixelEraserWidth
            case .lasso: return 0
            }
        }
        set {
            switch activeTool {
            case .monoline: monolineWidth = newValue
            case .calligraphy: calligraphyWidth = newValue
            case .highlighter: highlighterWidth = newValue
            case .eraser: pixelEraserWidth = newValue
            case .lasso: break
            }
        }
    }

    var widthRange: ClosedRange<CGFloat> {
        switch activeTool {
        case .monoline: return 0.8...14.0
        case .calligraphy: return 1.2...18.0
        case .highlighter: return 8.0...44.0
        case .eraser: return 6.0...64.0
        case .lasso: return 1.0...1.0
        }
    }

    func selectTool(_ tool: DrawingToolKind) {
        if activeTool != .eraser {
            previousNonEraserTool = activeTool
        }
        activeTool = tool
    }

    func toggleEraser() {
        if activeTool == .eraser {
            activeTool = previousNonEraserTool
        } else {
            previousNonEraserTool = activeTool
            activeTool = .eraser
        }
    }

    func handleEraserStrokeFinished() {
        if activeTool == .eraser && eraserAutoReturn {
            activeTool = previousNonEraserTool
        }
    }

    func effectiveUseDarkPalette(forBackgroundIsDark bgIsDark: Bool) -> Bool {
        switch palettePreference {
        case .auto: return bgIsDark
        case .darkOLED: return true
        case .lightPaper: return false
        }
    }

    /// Automatically swaps default ink preset (e.g. white <-> black, or preset light <-> dark variant)
    /// when moving from an OLED black notebook to a white notebook so ink is always immediately visible.
    func adaptColorIfNeeded(forBackgroundIsDark bgIsDark: Bool) {
        guard lastBackgroundWasDark != bgIsDark else { return }
        let oldWasDark = lastBackgroundWasDark
        lastBackgroundWasDark = bgIsDark
        guard let oldWasDark else {
            // Initial setup
            if !bgIsDark && penColorHex.uppercased() == "#FFFFFF" {
                penColorHex = "#111111"
            }
            return
        }
        // If current pen color matches one of the curated presets from the previous mode, adapt it cleanly.
        if let matchingPreset = PenColorPreset.defaults.first(where: {
            $0.hex(forDarkBackground: oldWasDark).caseInsensitiveCompare(penColorHex) == .orderedSame
        }) {
            penColorHex = matchingPreset.hex(forDarkBackground: bgIsDark)
        }
        if let matchingHighlighter = PenColorPreset.defaults.first(where: {
            $0.hex(forDarkBackground: oldWasDark).caseInsensitiveCompare(highlighterColorHex) == .orderedSame
        }) {
            highlighterColorHex = matchingHighlighter.hex(forDarkBackground: bgIsDark)
        }
    }

    func makePKTool() -> PKTool {
        switch activeTool {
        case .monoline:
            return PKInkingTool(.monoline, color: UIColor(hex: penColorHex), width: monolineWidth)
        case .calligraphy:
            return PKInkingTool(.fountainPen, color: UIColor(hex: penColorHex), width: calligraphyWidth)
        case .highlighter:
            let color = UIColor(hex: highlighterColorHex, alpha: 0.40)
            return PKInkingTool(.marker, color: color, width: highlighterWidth)
        case .eraser:
            switch eraserKind {
            case .pixel:
                return PKEraserTool(.bitmap, width: pixelEraserWidth)
            case .stroke:
                return PKEraserTool(.vector)
            }
        case .lasso:
            return PKLassoTool()
        }
    }
}
