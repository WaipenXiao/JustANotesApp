import SwiftUI
import UIKit

/// Dimension-2 Floating Liquid Glass Color Sub-Selector:
/// Automatically tracks Apple's floating `PKToolPicker` (expanded OR minimized bubble!)
/// and exposes the exact custom favorite colors belonging to whichever tool is currently selected
/// (e.g., 4 colors for Bolígrafo clásico, 4 different colors for Bolígrafo uniforme, 4 for Subrayador).
struct FloatingToolColorBar: View {
    let commandBus: CanvasCommandBus
    let isSidebarPresented: Bool

    private var activeSlot: DockToolSlot? {
        guard commandBus.currentToolIsInking else { return nil }
        return commandBus.paletteStore.slot(forKind: commandBus.activeToolKind)
    }

    var body: some View {
        GeometryReader { geo in
            if let slot = activeSlot, !slot.favoriteColors.isEmpty {
                let placement = computePlacement(
                    in: geo.size,
                    obscured: commandBus.toolPickerObscuredFrame,
                    colorCount: slot.favoriteColors.count
                )

                colorPillContent(for: slot, isVertical: placement.isVertical)
                    .background(Color.black.opacity(0.001))
                    .onTapGesture {}
                    .liquidGlassCapsule()
                    .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                    .position(placement.center)
                    .transition(.scale(scale: 0.90).combined(with: .opacity))
                    .animation(.spring(response: 0.28, dampingFraction: 0.84), value: placement.center)
                    .animation(.spring(response: 0.24, dampingFraction: 0.86), value: slot.kind)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func colorPillContent(for slot: DockToolSlot, isVertical: Bool) -> some View {
        let layout = isVertical
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))

        layout {
            // Subtle icon badge showing which tool's 2D color row is currently active
            Image(systemName: slot.kind.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.75))
                .frame(width: 28, height: 28)

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: isVertical ? 18 : 1, height: isVertical ? 1 : 18)

            ForEach(Array(slot.favoriteColors.enumerated()), id: \.offset) { _, hex in
                let isSelected = commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame
                Button {
                    commandBus.setToolColor(hex: hex)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: isSelected ? 24 : 21, height: isSelected ? 24 : 21)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        isSelected ? Color.white : Color.white.opacity(0.28),
                                        lineWidth: isSelected ? 2.4 : 1.0
                                    )
                            )
                            .shadow(color: isSelected ? Color(hex: hex).opacity(0.55) : .clear, radius: 5)
                    }
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            Button {
                commandBus.openPaletteEditor(for: slot.kind)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Editar colores de \(slot.kind.displayName)")
        }
        .padding(.horizontal, isVertical ? 6 : 8)
        .padding(.vertical, isVertical ? 8 : 5)
    }

    private struct Placement {
        let center: CGPoint
        let isVertical: Bool
    }

    private func computePlacement(in size: CGSize, obscured: CGRect, colorCount: Int) -> Placement {
        // Approximate pill dimensions so clamping keeps it 100% onscreen & clear of sidebar
        let pillLong = CGFloat(colorCount) * 38 + 92
        let pillShort: CGFloat = 46
        let margin: CGFloat = 14
        let minLeftX: CGFloat = isSidebarPresented ? 310 : margin

        // Fallback if Apple's PKToolPicker frame isn't reported yet
        guard !obscured.isNull && !obscured.isEmpty && obscured.width > 10 && obscured.height > 10 else {
            let x = max(minLeftX + pillLong * 0.5, min(size.width - margin - pillLong * 0.5, size.width * 0.5))
            return Placement(center: CGPoint(x: x, y: size.height - 118), isVertical: false)
        }

        let isMinimizedBubble = obscured.width <= 110 && obscured.height <= 110
        let isVerticalDock = !isMinimizedBubble && obscured.height > obscured.width * 1.35

        if isVerticalDock {
            let isOnLeft = obscured.midX < size.width * 0.5
            let rawX = isOnLeft ? (obscured.maxX + 12 + pillShort * 0.5) : (obscured.minX - 12 - pillShort * 0.5)
            let clampedX = max(minLeftX + pillShort * 0.5, min(size.width - margin - pillShort * 0.5, rawX))
            let clampedY = max(120 + pillLong * 0.5, min(size.height - margin - pillLong * 0.5, obscured.midY))
            return Placement(center: CGPoint(x: clampedX, y: clampedY), isVertical: true)
        }

        if isMinimizedBubble {
            // Slide cleanly out horizontally right beside the minimized Apple Pencil bubble!
            let isOnRight = obscured.midX >= size.width * 0.5
            let rawX = isOnRight
                ? (obscured.minX - 12 - pillLong * 0.5)
                : (obscured.maxX + 12 + pillLong * 0.5)
            let clampedX = max(minLeftX + pillLong * 0.5, min(size.width - margin - pillLong * 0.5, rawX))
            let clampedY = max(120, min(size.height - 32, obscured.midY))
            return Placement(center: CGPoint(x: clampedX, y: clampedY), isVertical: false)
        }

        // Standard horizontal expanded Apple PKToolPicker dock: float 12pt directly above (or below if docked at top)
        let isTopDock = obscured.midY < size.height * 0.35
        let rawY = isTopDock
            ? (obscured.maxY + 12 + pillShort * 0.5)
            : (obscured.minY - 12 - pillShort * 0.5)
        let clampedY = max(116, min(size.height - margin - pillShort * 0.5, rawY))
        let clampedX = max(minLeftX + pillLong * 0.5, min(size.width - margin - pillLong * 0.5, obscured.midX))
        return Placement(center: CGPoint(x: clampedX, y: clampedY), isVertical: false)
    }
}
