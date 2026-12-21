import SwiftUI

struct NewNotebookSheet: View {
    let store: LibraryStore
    let initialFolderID: UUID?

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var selectedFolderID: UUID?
    @State private var config: PaperConfig

    init(store: LibraryStore, initialFolderID: UUID?) {
        self.store = store
        self.initialFolderID = initialFolderID
        _selectedFolderID = State(initialValue: initialFolderID)
        _config = State(initialValue: store.defaultNewNotebookPaperConfig)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cuaderno") {
                    TextField("Nombre del cuaderno", text: $title)
                        .submitLabel(.done)

                    Picker("Carpeta", selection: $selectedFolderID) {
                        Text("Raíz (sin carpeta)").tag(UUID?.none)
                        ForEach(store.folders.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { folder in
                            Label(folder.name, systemImage: "folder")
                                .tag(UUID?.some(folder.id))
                        }
                    }
                }

                Section("Vista previa del papel") {
                    HStack {
                        Spacer()
                        PaperMiniPreview(config: config)
                            .frame(width: 140, height: 196)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Color de fondo") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(PaperConfig.backgroundPresets, id: \.hex) { preset in
                                let isSelected = config.backgroundColorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                                Button {
                                    config.backgroundColorHex = preset.hex
                                    config.ruledLines.colorHex = preset.defaultLineHex
                                } label: {
                                    VStack(spacing: 5) {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color(hex: preset.hex))
                                            .frame(width: 44, height: 44)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: isSelected ? 3 : 1)
                                            )
                                        Text(preset.name)
                                            .font(.caption2)
                                            .foregroundStyle(isSelected ? .primary : .secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .hoverEffect(.highlight)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    ColorPicker(
                        "Color personalizado (RGB)",
                        selection: Binding(
                            get: { Color(hex: config.backgroundColorHex) },
                            set: { config.backgroundColorHex = $0.hexString }
                        ),
                        supportsOpacity: false
                    )
                }

                Section("Tamaño y formato") {
                    Picker("Tamaño de papel", selection: $config.paperSize) {
                        ForEach(PaperSize.allCases) { size in
                            Text("\(size.displayName) (\(size.subtitle))").tag(size)
                        }
                    }

                    Picker("Modo de página", selection: $config.layoutMode) {
                        ForEach(PaperLayoutMode.allCases) { mode in
                            Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section("Rayas para escribir recto") {
                    Toggle("Mostrar rayas", isOn: $config.ruledLines.enabled)

                    if config.ruledLines.enabled {
                        ColorPicker(
                            "Color de las rayas",
                            selection: Binding(
                                get: { Color(hex: config.ruledLines.colorHex) },
                                set: { config.ruledLines.colorHex = $0.hexString }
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
                            Slider(value: $config.ruledLines.opacity, in: 0.04...1.0)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Espaciado entre líneas")
                                Spacer()
                                Text("\(Int(config.ruledLines.spacing)) pt")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $config.ruledLines.spacing, in: 16...52, step: 2)
                        }
                    }
                }
            }
            .navigationTitle("Nuevo cuaderno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear") {
                        let fallbackName = "Cuaderno \(store.notebooks.count + 1)"
                        store.createNotebook(
                            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : title,
                            folderID: selectedFolderID,
                            paperConfig: config
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

struct PaperMiniPreview: View {
    let config: PaperConfig

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(config.backgroundColor)

            if config.ruledLines.enabled {
                Canvas { context, size in
                    let scaledSpacing = max(6, config.ruledLines.spacing * 0.38)
                    var y: CGFloat = scaledSpacing * 1.4
                    while y < size.height - 8 {
                        var path = Path()
                        path.move(to: CGPoint(x: 10, y: y))
                        path.addLine(to: CGPoint(x: size.width - 10, y: y))
                        context.stroke(
                            path,
                            with: .color(Color(hex: config.ruledLines.colorHex, opacity: config.ruledLines.opacity)),
                            lineWidth: 0.8
                        )
                        y += scaledSpacing
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack {
                Spacer()
                HStack {
                    Text(config.paperSize.displayName)
                        .font(.caption2.bold())
                    Spacer()
                    Image(systemName: config.layoutMode == .infiniteVertical ? "arrow.down.to.line" : "doc.on.doc")
                        .font(.caption2)
                }
                .foregroundStyle(config.isDarkBackground ? Color.white.opacity(0.65) : Color.black.opacity(0.6))
                .padding(8)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}
