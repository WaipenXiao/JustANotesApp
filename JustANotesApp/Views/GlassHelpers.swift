import SwiftUI

extension View {
    /// Applies native iPadOS 26 Liquid Glass capsule styling.
    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        if let tint {
            if interactive {
                self.glassEffect(.regular.tint(tint).interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular.tint(tint), in: Capsule())
            }
        } else {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular, in: Capsule())
            }
        }
    }

    /// Applies native iPadOS 26 Liquid Glass rounded-rectangle styling.
    @ViewBuilder
    func liquidGlassCard(cornerRadius: CGFloat = 20, interactive: Bool = false, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if let tint {
            if interactive {
                self.glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                self.glassEffect(.regular.tint(tint), in: shape)
            }
        } else {
            if interactive {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        }
    }
}
