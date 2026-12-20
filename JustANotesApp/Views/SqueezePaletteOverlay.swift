import SwiftUI
import UIKit

/// Liquid Glass quick-switch floating palette anchored at the Apple Pencil Pro Squeeze hover location.
struct SqueezePaletteOverlay: View {
    @Bindable var toolState: ToolState
    let commandBus: CanvasCommandBus
    let isDarkPaper: Bool
    let anchor: CGPoint
    let containerSize: CGSize
    let onDismiss: () -> Void

    private var useDarkPalette: Bool {
        toolState.effectiveUseDarkPalette(forBackgroundIsDark: isDarkPaper)
    }

    private var clampedPosition: CGPoint {
        let halfW: CGFloat = 152
        let halfH: CGFloat = 78
        return CGPoint(
            x: max(halfW + 16, min(containerSize.width - halfW - 16, anchor.x)),
            y: max(halfH + 64, min(containerSize.height - halfH - 24, anchor.y - 36))
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    ForEach(DrawingToolKind.allCases) { kind in
                        let isSelected = toolState.activeTool == kind
                        Button {
                            toolState.selectTool(kind)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onDismiss()
                        } label: {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                .frame(width: 38, height: 34)
                                .background(
                                    Capsule().fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Divider().frame(height: 20)

                    Button {
                        commandBus.undo()
                        onDismiss()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 32, height: 34)
                    }
                    .buttonStyle(.plain)
                    .disabled(!commandBus.canUndo)
                }

                HStack(spacing: 8) {
                    ForEach(PenColorPreset.defaults) { preset in
                        let hex = preset.hex(forDarkBackground: useDarkPalette)
                        let isSelected = toolState.currentColorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            if !toolState.activeTool.isInkingTool {
                                toolState.selectTool(.monoline)
                            }
                            toolState.currentColorHex = hex
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onDismiss()
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle().strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: isSelected ? 2.5 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .liquidGlassCard(cornerRadius: 24)
            .position(clampedPosition)
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        }
    }
}
