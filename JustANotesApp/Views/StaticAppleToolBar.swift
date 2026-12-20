import SwiftUI
import UIKit

/// Static top-mounted Apple Notes-inspired Liquid Glass tool dock:
/// - Positioned immediately after the left document-actions capsule (ideal for right-handed users!)
/// - Never drifts, never minimizes into a corner bubble, never clips lifted tool tips at the top
/// - Real chromatic Liquid Glass refraction: active tool & color swatches subtly reflect into the crystal body and beveled rim
struct StaticAppleToolBar: View {
    @Bindable var commandBus: CanvasCommandBus
    let isDarkPaper: Bool

    @State private var popoverToolKind: DockToolKind?

    private var activeSlot: DockToolSlot? {
        commandBus.paletteStore.slot(forKind: commandBus.activeToolKind)
    }

    private var activeAccentColor: Color {
        if let slot = activeSlot, slot.kind.isInking {
            return Color(hex: commandBus.currentToolColorHex)
        }
        return Color.white
    }

    private var swatchRimColors: [Color] {
        if let slot = activeSlot, slot.kind.isInking, !slot.favoriteColors.isEmpty {
            return [activeAccentColor.opacity(0.65)]
                + slot.favoriteColors.map { Color(hex: $0).opacity(0.55) }
                + [Color.white.opacity(0.28)]
        }
        return [
            Color.white.opacity(0.32),
            Color.white.opacity(0.14),
            Color.white.opacity(0.26)
        ]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Layer 0: True iPadOS 26 Liquid Glass capsule with real internal chromatic light caustics & color-tinted specular rim
            liquidGlassBackdrop

            // Layer 1: Tools + Dimension-2 color circles + width pill + editor trigger
            // Bottom clips cleanly to the capsule curve; top stays open so lifted selected tool tips NEVER clip!
            HStack(alignment: .bottom, spacing: 4) {
                // Dimension 1: All user-configured tools in exact custom order
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(commandBus.paletteStore.slots) { slot in
                        let isSelected = isSlotActive(slot)
                        Button {
                            handleToolTap(slot)
                        } label: {
                            ZStack(alignment: .bottom) {
                                // Subtle chromatic caustic glow directly behind selected/colored tool
                                if slot.kind.isInking {
                                    Circle()
                                        .fill(Color(hex: slot.colorHex).opacity(isSelected ? 0.34 : 0.14))
                                        .frame(width: 28, height: 28)
                                        .blur(radius: isSelected ? 9 : 7)
                                        .offset(y: -6)
                                }

                                AppleToolGraphic(
                                    kind: slot.kind,
                                    colorHex: slot.colorHex,
                                    eraserIsVector: slot.kind == .eraser ? commandBus.eraserIsVector : true
                                )
                                .offset(y: isSelected ? -6 : 8)
                                .scaleEffect(isSelected ? 1.08 : 0.94, anchor: .bottom)
                                .shadow(
                                    color: isSelected && slot.kind.isInking
                                        ? Color(hex: slot.colorHex).opacity(0.55)
                                        : .black.opacity(0.30),
                                    radius: isSelected ? 7 : 2,
                                    y: 2
                                )
                                .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isSelected)
                            }
                            .frame(width: 34, height: 58, alignment: .bottom)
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
                // Clip ONLY the bottom to match the 46pt glass capsule edge; keep top wide open so lifted tips NEVER clip!
                .mask(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 23,
                        bottomTrailingRadius: 23,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                    .frame(height: 84)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                )

                // Dimension 2: Active tool's own favorite color circles right beside the tools (1-tap switch!)
                if let slot = activeSlot, slot.kind.isInking, !slot.favoriteColors.isEmpty {
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1, height: 22)
                        .padding(.horizontal, 4)
                        .frame(height: 46)

                    HStack(spacing: 4) {
                        ForEach(Array(slot.favoriteColors.enumerated()), id: \.offset) { _, hex in
                            let isColorSelected = commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                commandBus.setToolColor(hex: hex)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                ZStack {
                                    // Ambient chromatic bleed into the glass drop around each color dot
                                    Circle()
                                        .fill(Color(hex: hex).opacity(isColorSelected ? 0.50 : 0.24))
                                        .frame(width: 26, height: 26)
                                        .blur(radius: isColorSelected ? 8 : 6)

                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: isColorSelected ? 22 : 19, height: isColorSelected ? 22 : 19)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(
                                                    isColorSelected ? Color.white : Color.white.opacity(0.32),
                                                    lineWidth: isColorSelected ? 2.2 : 0.9
                                                )
                                        )
                                }
                                .frame(width: 30, height: 46)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(height: 46)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }

                // Compact live width pill (tap for exact ±0.1 width + auto-return + finger toggle)
                if commandBus.currentToolSupportsWidth {
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1, height: 22)
                        .padding(.horizontal, 4)
                        .frame(height: 46)

                    Button {
                        popoverToolKind = commandBus.activeToolKind
                    } label: {
                        Text(String(format: "%.1f", commandBus.currentToolWidth))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 8)
                            .frame(height: 32)
                            .background(
                                Capsule().fill(Color.white.opacity(0.10))
                            )
                            .frame(height: 46)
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
                        .foregroundStyle(Color.primary.opacity(0.88))
                        .frame(width: 36, height: 46)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Personalizar herramientas y colores")
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 46, alignment: .bottom)
        .background(Color.black.opacity(0.001))
        .onTapGesture {}
        .animation(.spring(response: 0.24, dampingFraction: 0.85), value: commandBus.activeToolKind)
        .animation(.easeOut(duration: 0.22), value: commandBus.currentToolColorHex)
    }

    /// True iPadOS 26 Liquid Glass capsule that subtly refracts the active tool's color and swatch palette into its crystal rim.
    private var liquidGlassBackdrop: some View {
        let isInking = activeSlot?.kind.isInking == true
        let tintColor: Color? = isInking ? activeAccentColor.opacity(0.12) : nil

        return ZStack {
            // Subtle internal chromatic wash clipped inside the glass capsule
            if isInking {
                LinearGradient(
                    colors: swatchRimColors.map { $0.opacity(0.22) },
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .blur(radius: 14)
                .clipShape(Capsule())
            }

            // Native iPadOS 26 optical Liquid Glass layer
            Capsule()
                .fill(Color.clear)
                .liquidGlassCapsule(tint: tintColor)

            // Chromatic beveled crystal rim reflecting active pen & color swatches along the edges
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: swatchRimColors,
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.15
                )
                .blendMode(.plusLighter)

            // Crisp top specular glass highlight
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.clear, Color.white.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        }
        .frame(height: 46)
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
