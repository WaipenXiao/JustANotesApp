import SwiftUI
import UIKit

/// Static top-mounted Apple Notes-inspired Liquid Glass tool dock:
/// - Never drifts, never minimizes into a corner bubble, never steals canvas space
/// - Renders Apple-style vertical tool illustrations that lift smoothly when selected
/// - Shows the active tool's own Dimension-2 favorite color circles right beside the tools (1-tap switch!)
/// - Tapping an already-selected tool opens a clean Liquid Glass popover for that tool's colors, exact ±0.1 width, or eraser mode
struct StaticAppleToolBar: View {
    @Bindable var commandBus: CanvasCommandBus
    let isDarkPaper: Bool

    @State private var popoverToolKind: DockToolKind?

    private var activeSlot: DockToolSlot? {
        commandBus.paletteStore.slot(forKind: commandBus.activeToolKind)
    }

    var body: some View {
        HStack(spacing: 4) {
            // Dimension 1: All user-configured tools in exact custom order
            HStack(spacing: 2) {
                ForEach(commandBus.paletteStore.slots) { slot in
                    let isSelected = isSlotActive(slot)
                    Button {
                        handleToolTap(slot)
                    } label: {
                        ZStack(alignment: .bottom) {
                            AppleToolGraphic(
                                kind: slot.kind,
                                colorHex: slot.colorHex,
                                eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true
                            )
                            .offset(y: isSelected ? -2 : 9)
                            .scaleEffect(isSelected ? 1.06 : 0.94)
                            .shadow(
                                color: isSelected && slot.kind.isInking
                                    ? Color(hex: slot.colorHex).opacity(0.45)
                                    : .black.opacity(0.25),
                                radius: isSelected ? 6 : 2,
                                y: 2
                            )
                            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isSelected)
                        }
                        .frame(width: 36, height: 46)
                        .clipped()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: Binding(
                        get: { popoverToolKind == slot.kind },
                        set: { if !$0 { popoverToolKind = nil } }
                    )) {
                        toolQuickPopover(for: slot)
                    }
                }
            }

            // Dimension 2: Active tool's own favorite color circles right beside the tools (1-tap switch!)
            if let slot = activeSlot, slot.kind.isInking, !slot.favoriteColors.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 4)

                HStack(spacing: 4) {
                    ForEach(Array(slot.favoriteColors.enumerated()), id: \.offset) { _, hex in
                        let isColorSelected = commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            commandBus.setToolColor(hex: hex)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: isColorSelected ? 22 : 19, height: isColorSelected ? 22 : 19)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isColorSelected ? Color.white : Color.white.opacity(0.28),
                                            lineWidth: isColorSelected ? 2.2 : 0.9
                                        )
                                )
                                .shadow(color: isColorSelected ? Color(hex: hex).opacity(0.55) : .clear, radius: 4)
                                .frame(width: 30, height: 38)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }

            // Compact live width pill (tap for exact ±0.1 width + auto-return + finger toggle)
            if commandBus.currentToolSupportsWidth {
                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 4)

                Button {
                    popoverToolKind = commandBus.activeToolKind
                } label: {
                    Text(String(format: "%.1f", commandBus.currentToolWidth))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 8)
                        .frame(height: 36)
                        .background(
                            Capsule().fill(Color.white.opacity(0.09))
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Grosor preciso (±0.1)")
            }

            // Palette editor shortcut
            Button {
                commandBus.openPaletteEditor(for: nil)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(width: 36, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Personalizar herramientas y colores")
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(Color.black.opacity(0.001))
        .onTapGesture {}
        .liquidGlassCapsule()
        .animation(.spring(response: 0.24, dampingFraction: 0.85), value: commandBus.activeToolKind)
    }

    private func isSlotActive(_ slot: DockToolSlot) -> Bool {
        if slot.kind == .ruler {
            return commandBus.isRulerActive
        }
        return commandBus.activeToolKind == slot.kind
    }

    private func handleToolTap(_ slot: DockToolSlot) {
        if slot.kind == .ruler {
            commandBus.toggleRuler()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }

        if commandBus.activeToolKind == slot.kind {
            // Tapping an already-selected tool opens its contextual attributes popover (exact width, colors, or eraser mode)
            if slot.kind.isInking || slot.kind == .eraser {
                popoverToolKind = slot.kind
            }
        } else {
            commandBus.selectTool(kind: slot.kind)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    @ViewBuilder
    private func toolQuickPopover(for slot: DockToolSlot) -> some View {
        if slot.kind == .eraser {
            EraserQuickPopover(commandBus: commandBus)
        } else {
            PrecisePenPopover(
                commandBus: commandBus,
                isDarkPaper: isDarkPaper,
                onOpenPaletteEditor: {
                    popoverToolKind = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        commandBus.openPaletteEditor(for: slot.kind)
                    }
                }
            )
        }
    }
}

private struct EraserQuickPopover: View {
    @Bindable var commandBus: CanvasCommandBus

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Goma de borrar")
                .font(.headline)

            Picker("Tipo", selection: Binding(
                get: { commandBus.eraserIsVector },
                set: { commandBus.setEraserMode(isVector: $0) }
            )) {
                Text("Trazo entero").tag(true)
                Text("Píxel").tag(false)
            }
            .pickerStyle(.segmented)

            if !commandBus.eraserIsVector {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Tamaño de píxel")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(String(format: "%.1f", commandBus.currentToolWidth)) pt")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                    Slider(
                        value: Binding(
                            get: { commandBus.currentToolWidth },
                            set: { commandBus.setPreciseToolWidth(round($0 * 10) / 10) }
                        ),
                        in: 2.0...80.0
                    )
                }
            }

            Divider()

            Toggle(isOn: $commandBus.eraserAutoReturn) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Goma auto-retorno")
                        .font(.subheadline.weight(.medium))
                    Text("Vuelve al bolígrafo anterior al levantar el Pencil")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(width: 280)
    }
}
