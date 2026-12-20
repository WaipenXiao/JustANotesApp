import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: String, alpha: CGFloat = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 3:
            (r, g, b) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (r, g, b) = (int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            let a = CGFloat(int >> 24) / 255.0
            (r, g, b) = (int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
            self.init(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: a * alpha)
            return
        default:
            (r, g, b) = (0, 0, 0)
        }
        self.init(
            red: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: alpha
        )
    }

    var hexString: String {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(
                format: "#%02X%02X%02X",
                Int(round(max(0, min(1, r)) * 255)),
                Int(round(max(0, min(1, g)) * 255)),
                Int(round(max(0, min(1, b)) * 255))
            )
        }
        // Handle grayscale/monochrome colorspaces (e.g. UIColor.black / UIColor.white)
        var w: CGFloat = 0
        if getWhite(&w, alpha: &a) {
            let v = Int(round(max(0, min(1, w)) * 255))
            return String(format: "#%02X%02X%02X", v, v, v)
        }
        return "#000000"
    }

    var relativeLuminance: CGFloat {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if !getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            getWhite(&w, alpha: &a)
            r = w; g = w; b = w
        }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    var isDarkColor: Bool {
        relativeLuminance < 0.45
    }
}

extension Color {
    init(hex: String, opacity: Double = 1.0) {
        self.init(uiColor: UIColor(hex: hex, alpha: CGFloat(opacity)))
    }

    var hexString: String {
        UIColor(self).hexString
    }
}
