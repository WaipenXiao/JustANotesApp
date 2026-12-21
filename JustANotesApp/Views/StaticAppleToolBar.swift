import SwiftUI
import UIKit

/// Static top-mounted Apple Notes-inspired 100% native Liquid Glass tool dock:
/// - Positioned immediately after the left document-actions capsule (ideal for right-handed writers)
/// - Uses pure native `.glassEffect(.regular, in: Capsule())` — zero fake gradients, blurs, or painted rims
/// - Bottom edge of tool barrels clips flush with the capsule bottom; lifted selected tool tip stays 100% unclipped on top
struct StaticAppleToolBar: View {
    @Bindable var commandBus: CanvasCommandBus
    let isDarkPaper: Bool

    @State private var popoverToolKind: DockToolKind?

    private var activeSlot: DockToolSlot? {
        commandBus.paletteStore.slot(forKind: commandBus.activeToolKind)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            // Dimension 1: All user-configured tools in exact custom order
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(commandBus.paletteStore.slots) { slot in
                    let isSelected = isSlotActive(slot)
                    Button {
                        handleToolTap(slot)
                    } label: {
                        AppleToolGraphic(
                            kind: slot.kind,
                            colorHex: slot.colorHex,
                            eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true,
                            compact: true
                        )
                        .offset(y: isSelected ? -5 : 7)
                        .scaleEffect(isSelected ? 1.08 : 0.96, anchor: .bottom)
                        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isSelected)
                        .frame(width: 34, height: 46, alignment: .bottom)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .hoverEffect(.highlight)
                    .popover(isPresented: Binding(
                        get: { popoverToolKind == slot.kind },
                        set: { if !$0 { popoverToolKind = nil } }
                    )) {
                        toolQuickPopover(for: slot)
                    }
                }
            }
            // Exact bottom flush clip at y = 46, completely open 24pt above y = 0 so lifted tool tips NEVER clip!
            .mask {
                GeometryReader { g in
                    Rectangle()
                        .frame(width: g.size.width + 16, height: g.size.height + 24)
                        .offset(x: -8, y: -24)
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
                                .frame(width: 30, height: 38)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(.hoverEffect, Circle())
                        .hoverEffect(.highlight)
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
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.09)))
                        .frame(height: 42)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, Capsule())
                .hoverEffect(.highlight)
                .help("Grosor preciso (±0.1)")
            }

            // Palette editor shortcut
            Button {
                commandBus.openPaletteEditor(for: nil)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .frame(width: 36, height: 42)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
            .help("Personalizar herramientas y colores")
        }
        .padding(.horizontal, 12)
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
