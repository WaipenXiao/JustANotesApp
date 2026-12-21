import SwiftUI
import UIKit

/// Native Apple popover synced live with Apple's real PKToolPicker:
/// - Direct numeric thickness TextField + tactile -0.1 / +0.1 arrows
/// - 8 curated adaptive OLED/Light color presets + full RGB ColorPicker
/// - Auto-return eraser toggle & finger-drawing toggle
struct PrecisePenPopover: View {
    @Bindable var commandBus: CanvasCommandBus
    let isDarkPaper: Bool
    var onOpenPaletteEditor: (() -> Void)? = nil

    @State private var widthText: String = ""
    @State private var palettePreference: ColorPalettePreference = .auto
    @FocusState private var isWidthFieldFocused: Bool

    private var useDarkPalette: Bool {
        switch palettePreference {
        case .auto: return isDarkPaper
        case .darkOLED: return true
        case .lightPaper: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            // Header
            HStack {
                Text(commandBus.currentToolLabel)
                    .font(.headline)
                Spacer()
                if commandBus.currentToolIsInking {
                    Circle()
                        .fill(Color(hex: commandBus.currentToolColorHex))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
                }
            }

            // Precise Thickness Section (Direct Numeric Input + -0.1 / +0.1 arrows + Slider)
            if commandBus.currentToolSupportsWidth {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Grosor preciso (pt)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            commandBus.stepToolWidth(by: -0.1)
                            syncTextFromBus()
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.down")
                                Text("0.1")
                                    .monospacedDigit()
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 64, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)

                        TextField("2.4", text: $widthText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.center)
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .focused($isWidthFieldFocused)
                            .frame(height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                            .onSubmit {
                                commitWidthText()
                            }
                            .onChange(of: isWidthFieldFocused) { _, focused in
                                if !focused {
                                    commitWidthText()
                                }
                            }

                        Button {
                            commandBus.stepToolWidth(by: 0.1)
                            syncTextFromBus()
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.up")
                                Text("0.1")
                                    .monospacedDigit()
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 64, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }

                    Slider(
                        value: Binding(
                            get: { commandBus.currentToolWidth },
                            set: { newVal in
                                let stepped = round(newVal * 10) / 10
                                commandBus.setPreciseToolWidth(stepped)
                                syncTextFromBus()
                            }
                        ),
                        in: commandBus.currentToolWidthRange
                    )
                }
            } else {
                Text("Selecciona un bolígrafo, subrayador o goma de píxel en la paleta de Apple para ajustar el grosor.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // Adaptive OLED / Light Color Presets + Full RGB Picker
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Colores rápidos")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $palettePreference) {
                        ForEach(ColorPalettePreference.allCases) { pref in
                            Text(pref.displayName).tag(pref)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(PenColorPreset.defaults) { preset in
                        let hex = preset.hex(forDarkBackground: useDarkPalette)
                        let isSelected = commandBus.currentToolColorHex.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            commandBus.setToolColor(hex: hex)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Circle().strokeBorder(
                                            isSelected ? Color.accentColor : Color.primary.opacity(0.28),
                                            lineWidth: isSelected ? 3 : 1
                                        )
                                    )
                                Text(preset.name.components(separatedBy: " ").first ?? preset.name)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .hoverEffect(.highlight)
                    }
                }

                ColorPicker(
                    "Selector RGB completo",
                    selection: Binding(
                        get: { Color(hex: commandBus.currentToolColorHex) },
                        set: { commandBus.setToolColor(hex: $0.hexString) }
                    ),
                    supportsOpacity: false
                )
                .font(.subheadline.weight(.medium))
            }

            Divider()

            // Subtle corner-preserving handwriting smoothing slider
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Suavizado de escritura")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(commandBus.strokeSmoothing < 0.01 ? "Desactivado" : "\(Int(round(commandBus.strokeSmoothing * 100)))%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $commandBus.strokeSmoothing, in: 0.0...1.0, step: 0.05)
                Text("Reduce el temblor de la mano manteniendo las esquinas nítidas.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(isOn: $commandBus.geometrySnapEnabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Modo geometría")
                        .font(.subheadline.weight(.medium))
                    Text("Mantén al final del trazo para perfeccionar líneas, círculos, óvalos y cuadrados")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Eraser auto-return + finger drawing toggles
            Toggle(isOn: $commandBus.eraserAutoReturn) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Goma auto-retorno")
                        .font(.subheadline.weight(.medium))
                    Text("Vuelve al bolígrafo anterior al levantar el Pencil")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle("Permitir dibujar con el dedo", isOn: $commandBus.allowFingerDrawing)
                .font(.subheadline)

            if let onOpenPaletteEditor {
                Divider()

                Button {
                    onOpenPaletteEditor()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                        Text("Personalizar paleta de Apple Pencil…")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color.primary)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8, style: .continuous))
                .hoverEffect(.highlight)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            syncTextFromBus()
        }
        .onChange(of: commandBus.currentToolWidth) { _, _ in
            if !isWidthFieldFocused {
                syncTextFromBus()
            }
        }
    }

    private func syncTextFromBus() {
        widthText = String(format: "%.1f", commandBus.currentToolWidth)
    }

    private func commitWidthText() {
        let normalized = widthText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let parsed = Double(normalized) {
            let clamped = max(
                Double(commandBus.currentToolWidthRange.lowerBound),
                min(Double(commandBus.currentToolWidthRange.upperBound), parsed)
            )
            commandBus.setPreciseToolWidth(CGFloat(clamped))
        }
        syncTextFromBus()
    }
}
