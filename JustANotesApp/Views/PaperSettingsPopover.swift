import SwiftUI

struct PaperSettingsPopover: View {
    let notebook: Notebook
    let store: LibraryStore

    @State private var config: PaperConfig

    init(notebook: Notebook, store: LibraryStore) {
        self.notebook = notebook
        self.store = store
        _config = State(initialValue: notebook.paperConfig)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Fondo del papel") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(PaperConfig.backgroundPresets, id: \.hex) { preset in
                                let isSelected = config.backgroundColorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                                Button {
                                    config.backgroundColorHex = preset.hex
                                    config.ruledLines.colorHex = preset.defaultLineHex
                                    apply()
                                } label: {
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color(hex: preset.hex))
                                            .frame(width: 38, height: 38)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: isSelected ? 2.5 : 1)
                                            )
                                        Text(preset.name)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .hoverEffect(.highlight)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    ColorPicker(
                        "Color personalizado",
                        selection: Binding(
                            get: { Color(hex: config.backgroundColorHex) },
                            set: {
                                config.backgroundColorHex = $0.hexString
                                apply()
                            }
                        ),
                        supportsOpacity: false
                    )
                }

                Section("Rayas") {
                    Toggle("Mostrar rayas", isOn: Binding(
                        get: { config.ruledLines.enabled },
                        set: {
                            config.ruledLines.enabled = $0
                            apply()
                        }
                    ))

                    if config.ruledLines.enabled {
                        ColorPicker(
                            "Color de las rayas",
                            selection: Binding(
                                get: { Color(hex: config.ruledLines.colorHex) },
                                set: {
                                    config.ruledLines.colorHex = $0.hexString
                                    apply()
                                }
                            ),
                            supportsOpacity: false
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Opacidad")
                                Spacer()
                                Text("\(Int(round(config.ruledLines.opacity * 100)))%")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { config.ruledLines.opacity },
                                    set: {
                                        config.ruledLines.opacity = $0
                                        apply()
                                    }
                                ),
                                in: 0.04...1.0
                            )
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Espaciado")
                                Spacer()
                                Text("\(Int(config.ruledLines.spacing)) pt")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(
                                value: Binding(
                                    get: { config.ruledLines.spacing },
                                    set: {
                                        config.ruledLines.spacing = $0
                                        apply()
                                    }
                                ),
                                in: 16...52,
                                step: 2
                            )
                        }
                    }
                }

                Section("Formato de hoja") {
                    Picker("Tamaño", selection: Binding(
                        get: { config.paperSize },
                        set: {
                            config.paperSize = $0
                            apply()
                        }
                    )) {
                        ForEach(PaperSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Modo", selection: Binding(
                        get: { config.layoutMode },
                        set: {
                            config.layoutMode = $0
                            apply()
                        }
                    )) {
                        ForEach(PaperLayoutMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }
            }
            .navigationTitle("Ajustes del papel")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 340, height: 500)
    }

    private func apply() {
        store.updatePaperConfig(for: notebook.id, config: config)
    }
}
