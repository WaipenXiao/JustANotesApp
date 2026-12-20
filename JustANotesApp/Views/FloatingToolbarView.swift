import PhotosUI
import SwiftUI
import UIKit

struct FloatingToolbarView: View {
    @Bindable var toolState: ToolState
    let commandBus: CanvasCommandBus
    let notebook: Notebook
    let store: LibraryStore
    let onRequestCamera: () -> Void
    let onRequestExportPDF: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var showingWidthPopover = false
    @State private var showingEraserPopover = false
    @State private var showingColorPopover = false
    @State private var showingPaperSettings = false

    private var useDarkPalette: Bool {
        toolState.effectiveUseDarkPalette(forBackgroundIsDark: notebook.paperConfig.isDarkBackground)
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            if toolState.isToolbarCollapsed {
                collapsedBar
            } else {
                expandedBar
            }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    await MainActor.run {
                        commandBus.insertImage(uiImage)
                        selectedPhotoItem = nil
                    }
                }
            }
        }
    }

    // MARK: - Collapsed Pill

    private var collapsedBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    toolState.isToolbarCollapsed = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: toolState.activeTool.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(toolState.activeTool.isInkingTool ? Color(hex: toolState.currentColorHex) : .primary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule(interactive: true)
        }
    }

    // MARK: - Expanded Liquid Glass Toolbar

    private var expandedBar: some View {
        HStack(spacing: 6) {
            // Undo / Redo
            Group {
                iconButton("arrow.uturn.backward", disabled: !commandBus.canUndo) {
                    commandBus.undo()
                }
                iconButton("arrow.uturn.forward", disabled: !commandBus.canRedo) {
                    commandBus.redo()
                }
            }

            dividerPill

            // Writing & Editing Tools
            toolButton(.monoline) {
                if toolState.activeTool == .monoline {
                    showingWidthPopover.toggle()
                } else {
                    toolState.selectTool(.monoline)
                }
            }
            .popover(isPresented: Binding(
                get: { showingWidthPopover && toolState.activeTool == .monoline },
                set: { showingWidthPopover = $0 }
            )) {
                strokeWidthPopover(title: "Bolígrafo uniforme (sin presión)")
            }

            toolButton(.calligraphy) {
                if toolState.activeTool == .calligraphy {
                    showingWidthPopover.toggle()
                } else {
                    toolState.selectTool(.calligraphy)
                }
            }
            .popover(isPresented: Binding(
                get: { showingWidthPopover && toolState.activeTool == .calligraphy },
                set: { showingWidthPopover = $0 }
            )) {
                strokeWidthPopover(title: "Caligrafía (con presión)")
            }

            toolButton(.highlighter) {
                if toolState.activeTool == .highlighter {
                    showingWidthPopover.toggle()
                } else {
                    toolState.selectTool(.highlighter)
                }
            }
            .popover(isPresented: Binding(
                get: { showingWidthPopover && toolState.activeTool == .highlighter },
                set: { showingWidthPopover = $0 }
            )) {
                strokeWidthPopover(title: "Subrayador (giroscopio Pencil Pro)")
            }

            toolButton(.eraser) {
                if toolState.activeTool == .eraser {
                    showingEraserPopover.toggle()
                } else {
                    toolState.selectTool(.eraser)
                }
            }
            .popover(isPresented: $showingEraserPopover) {
                eraserPopover
            }

            toolButton(.lasso) {
                toolState.selectTool(.lasso)
            }

            dividerPill

            // Curated Adaptive Color Swatches (quick access) + Full RGB Popover
            HStack(spacing: 5) {
                ForEach(PenColorPreset.defaults.prefix(5)) { preset in
                    let hex = preset.hex(forDarkBackground: useDarkPalette)
                    colorDot(hex: hex, isSelected: toolState.currentColorHex.caseInsensitiveCompare(hex) == .orderedSame)
                }

                Button {
                    showingColorPopover.toggle()
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                                    center: .center
                                )
                            )
                            .frame(width: 22, height: 22)
                        Circle()
                            .fill(Color(hex: toolState.currentColorHex))
                            .frame(width: 11, height: 11)
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingColorPopover) {
                    colorPalettePopover
                }
            }

            dividerPill

            // Photos Menu (Take, Library, Paste)
            Menu {
                Button {
                    onRequestCamera()
                } label: {
                    Label("Tomar foto", systemImage: "camera")
                }

                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
                }

                Button {
                    if let pasted = UIPasteboard.general.image {
                        commandBus.insertImage(pasted)
                    }
                } label: {
                    Label("Pegar del portapapeles", systemImage: "doc.on.clipboard")
                }
            } label: {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)

            // Pencil Mode (Draw over Photos vs Select/Edit Photos)
            Button {
                toolState.drawOverPhotosMode.toggle()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: toolState.drawOverPhotosMode ? "pencil.and.outline" : "hand.point.up.left.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(toolState.drawOverPhotosMode ? Color.accentColor : Color.orange)
                    .frame(width: 32, height: 32)
                    .background(
                        Circle()
                            .fill((toolState.drawOverPhotosMode ? Color.accentColor : Color.orange).opacity(0.18))
                    )
            }
            .buttonStyle(.plain)
            .help(toolState.drawOverPhotosMode
                  ? "Modo lápiz activo: dibuja encima de las fotos sin seleccionarlas"
                  : "Modo editar fotos: toca una foto para moverla, escalarla o recortarla")

            dividerPill

            // Paper Settings
            Button {
                showingPaperSettings.toggle()
            } label: {
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingPaperSettings) {
                PaperSettingsPopover(notebook: notebook, store: store)
            }

            // Export PDF
            iconButton("square.and.arrow.up", disabled: false) {
                onRequestExportPDF()
            }

            // Collapse Toolbar
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    toolState.isToolbarCollapsed = true
                }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 32)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .liquidGlassCapsule()
    }

    // MARK: - Subcomponents

    private var dividerPill: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.16))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 2)
    }

    private func iconButton(_ systemImage: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.4) : Color.primary)
                .frame(width: 30, height: 32)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func toolButton(_ kind: DrawingToolKind, action: @escaping () -> Void) -> some View {
        let isSelected = toolState.activeTool == kind
        return Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .frame(width: 34, height: 32)
                    .background(
                        Circle()
                            .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                    )

                if kind == .eraser && toolState.eraserAutoReturn {
                    Image(systemName: "arrow.uturn.left")
                        .font(.system(size: 8, weight: .black))
                        .foregroundStyle(.orange)
                        .offset(x: 2, y: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func colorDot(hex: String, isSelected: Bool) -> some View {
        Button {
            if !toolState.activeTool.isInkingTool {
                toolState.selectTool(toolState.previousNonEraserTool.isInkingTool ? toolState.previousNonEraserTool : .monoline)
            }
            toolState.currentColorHex = hex
        } label: {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 20, height: 20)
                .overlay(
                    Circle()
                        .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.28), lineWidth: isSelected ? 2.5 : 1)
                )
                .scaleEffect(isSelected ? 1.12 : 1.0)
                .frame(width: 24, height: 28)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Popovers

    private func strokeWidthPopover(title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)

            HStack {
                Text("Grosor")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f pt", toolState.currentWidth))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
            }

            Slider(
                value: Binding(
                    get: { toolState.currentWidth },
                    set: { toolState.currentWidth = $0 }
                ),
                in: toolState.widthRange
            )

            // Quick thickness presets
            HStack(spacing: 12) {
                let presets: [CGFloat] = toolState.activeTool == .highlighter
                    ? [10, 16, 24, 34]
                    : [1.5, 2.8, 5.0, 8.5]
                ForEach(presets, id: \.self) { size in
                    Button {
                        toolState.currentWidth = size
                    } label: {
                        Circle()
                            .fill(Color(hex: toolState.currentColorHex))
                            .frame(width: min(26, max(6, size * 1.4)), height: min(26, max(6, size * 1.4)))
                            .frame(width: 36, height: 36)
                            .background(
                                Circle().fill(abs(toolState.currentWidth - size) < 0.4 ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Toggle("Permitir dibujar con el dedo", isOn: $toolState.allowFingerDrawing)
                .font(.subheadline)
        }
        .padding(18)
        .frame(width: 280)
    }

    private var eraserPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Goma de borrar")
                .font(.headline)

            Picker("Modo de goma", selection: $toolState.eraserKind) {
                ForEach(EraserKind.allCases) { kind in
                    Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            if toolState.eraserKind == .pixel {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Tamaño del borrador")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(toolState.pixelEraserWidth)) pt")
                            .font(.subheadline.monospacedDigit())
                    }
                    Slider(value: $toolState.pixelEraserWidth, in: 6...64)
                }
            }

            Divider()

            Toggle(isOn: $toolState.eraserAutoReturn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-volver al lápiz")
                        .font(.subheadline.weight(.medium))
                    Text("Al levantar el Apple Pencil vuelve a la herramienta anterior")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(width: 300)
    }

    private var colorPalettePopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(toolState.activeTool == .highlighter ? "Color del subrayador" : "Color del bolígrafo")
                    .font(.headline)
                Spacer()
            }

            Picker("Paleta adaptada", selection: $toolState.palettePreference) {
                ForEach(ColorPalettePreference.allCases) { pref in
                    Text(pref.displayName).tag(pref)
                }
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                ForEach(PenColorPreset.defaults) { preset in
                    let hex = preset.hex(forDarkBackground: useDarkPalette)
                    let isSelected = toolState.currentColorHex.caseInsensitiveCompare(hex) == .orderedSame
                    Button {
                        if !toolState.activeTool.isInkingTool {
                            toolState.selectTool(.monoline)
                        }
                        toolState.currentColorHex = hex
                    } label: {
                        VStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 32, height: 32)
                                .overlay(
                                    Circle().strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.25), lineWidth: isSelected ? 3 : 1)
                                )
                            Text(preset.name.components(separatedBy: " ").first ?? preset.name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            ColorPicker(
                "Selector RGB completo",
                selection: Binding(
                    get: { Color(hex: toolState.currentColorHex) },
                    set: { newColor in
                        if !toolState.activeTool.isInkingTool {
                            toolState.selectTool(.monoline)
                        }
                        toolState.currentColorHex = newColor.hexString
                    }
                ),
                supportsOpacity: false
            )
            .font(.subheadline.weight(.medium))
        }
        .padding(18)
        .frame(width: 300)
    }
}
