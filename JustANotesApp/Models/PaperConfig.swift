import CoreGraphics
import Foundation
import SwiftUI
import UIKit

enum PaperSize: String, Codable, CaseIterable, Identifiable {
    case a5 = "A5"
    case a4 = "A4"
    case a3 = "A3"
    case a2 = "A2"

    var id: String { rawValue }

    var displayName: String { rawValue }

    /// Standard ISO 216 dimensions in PDF points (72 dpi, portrait).
    var pointSize: CGSize {
        switch self {
        case .a5: return CGSize(width: 420, height: 595)
        case .a4: return CGSize(width: 595, height: 842)
        case .a3: return CGSize(width: 842, height: 1191)
        case .a2: return CGSize(width: 1191, height: 1684)
        }
    }

    var subtitle: String {
        switch self {
        case .a5: return "148 × 210 mm"
        case .a4: return "210 × 297 mm"
        case .a3: return "297 × 420 mm"
        case .a2: return "420 × 594 mm"
        }
    }
}

enum PaperLayoutMode: String, Codable, CaseIterable, Identifiable {
    case paginated
    case infiniteVertical

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .paginated: return "Páginas separadas"
        case .infiniteVertical: return "Página infinita hacia abajo"
        }
    }

    var systemImage: String {
        switch self {
        case .paginated: return "doc.on.doc"
        case .infiniteVertical: return "scroll"
        }
    }
}

struct RuledLinesConfig: Codable, Hashable {
    var enabled: Bool
    var colorHex: String
    var opacity: Double
    var spacing: CGFloat

    init(
        enabled: Bool = true,
        colorHex: String = "#FFFFFF",
        opacity: Double = 0.14,
        spacing: CGFloat = 28
    ) {
        self.enabled = enabled
        self.colorHex = colorHex
        self.opacity = opacity
        self.spacing = spacing
    }
}

struct PaperConfig: Codable, Hashable {
    var backgroundColorHex: String
    var paperSize: PaperSize
    var layoutMode: PaperLayoutMode
    var ruledLines: RuledLinesConfig

    init(
        backgroundColorHex: String = "#000000",
        paperSize: PaperSize = .a4,
        layoutMode: PaperLayoutMode = .paginated,
        ruledLines: RuledLinesConfig = RuledLinesConfig()
    ) {
        self.backgroundColorHex = backgroundColorHex
        self.paperSize = paperSize
        self.layoutMode = layoutMode
        self.ruledLines = ruledLines
    }

    var isDarkBackground: Bool {
        UIColor(hex: backgroundColorHex).isDarkColor
    }

    var backgroundColor: Color {
        Color(hex: backgroundColorHex)
    }

    var backgroundUIColor: UIColor {
        UIColor(hex: backgroundColorHex)
    }

    static let backgroundPresets: [(name: String, hex: String, defaultLineHex: String)] = [
        ("Negro OLED", "#000000", "#FFFFFF"),
        ("Grafito", "#141416", "#FFFFFF"),
        ("Azul noche", "#0B1220", "#8AB4F8"),
        ("Blanco puro", "#FFFFFF", "#1C1C1E"),
        ("Papel cálido", "#FBF8F1", "#6E6557"),
        ("Crema suave", "#F4EFE6", "#5E5649")
    ]
}
