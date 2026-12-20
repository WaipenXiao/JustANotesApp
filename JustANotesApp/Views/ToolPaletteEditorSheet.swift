import PencilKit
import SwiftUI
import UIKit

/// Native iPadOS 26 2D Palette Editor:
/// - Dimension 1: Choose which native Apple Pencil tools appear in `PKToolPicker` and in what exact order.
/// - Dimension 2: Configure each tool's exact 0.1pt width and its own dedicated list of favorite colors.
struct ToolPaletteEditorSheet: View {
    @Bindable var commandBus: CanvasCommandBus
    let paletteStore: ToolPaletteStore
    let isDarkPaper: Bool
    let initialEditingKind: DockToolKind?
    let onSlotPropertiesChanged: (DockToolSlot) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editingSlotID: UUID?
    @State private var editMode: EditMode = .inactive
    @State private var showingResetConfirm = false
    @State private var didApplyInitialSelection = false

    var body: some View {
        NavigationStack {
            List {
                // Live 2D visual preview: tools + each tool's Dimension-2 color dots underneath
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(paletteStore.slots) { slot in
                                Button {
                                    if editMode == .inactive {
                                        editingSlotID = slot.id
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        ZStack {
                                            Circle()
                                                .fill(slot.kind.isInking
                                                      ? Color(hex: slot.colorHex).opacity(0.20)
                                                      : Color.white.opacity(0.10))
                                                .frame(width: 40, height: 40)
                                                .overlay(
                                                    Circle().strokeBorder(
                                                        slot.kind.isInking
                                                            ? Color(hex: slot.colorHex).opacity(0.85)
                                                            : Color.white.opacity(0.22),
                                                        lineWidth: 1.5
                                                    )
                                                )

                                            Image(systemName: slot.kind.systemImage)
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundStyle(slot.kind.isInking ? Color(hex: slot.colorHex) : Color.primary)
                                        }

                                        Text(slot.kind.shortName)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(Color.primary.opacity(0.85))
                                            .lineLimit(1)

                                        if slot.kind.isInking {
                                            HStack(spacing: 3) {
                                                ForEach(Array(slot.favoriteColors.prefix(5).enumerated()), id: \.offset) { _, hex in
                                                    Circle()
                                                        .fill(Color(hex: hex))
                                                        .frame(width: 7, height: 7)
                                                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                                                }
                                            }
                                        } else {
                                            Color.clear.frame(height: 7)
                                        }
                                    }
                                    .frame(width: 62)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    Text("Paleta 2D (Herramientas + colores rápidos)")
                }

                // Reorderable Dimension-1 tool list
                Section {
                    ForEach(paletteStore.slots) { slot in
                        HStack(spacing: 12) {
                            Button {
                                editingSlotID = slot.id
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(slot.kind.isInking
                                                  ? Color(hex: slot.colorHex).opacity(0.18)
                                                  : Color.white.opacity(0.08))
                                            .frame(width: 36, height: 36)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(
                                                        slot.kind.isInking
                                                            ? Color(hex: slot.colorHex).opacity(0.65)
                                                            : Color.white.opacity(0.18),
                                                        lineWidth: 1
                                                    )
                                            )

                                        Image(systemName: slot.kind.systemImage)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(slot.kind.isInking ? Color(hex: slot.colorHex) : Color.primary)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(slot.kind.displayName)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(Color.primary)

                                        if slot.kind.isInking {
                                            HStack(spacing: 6) {
                                                Text("\(String(format: "%.1f", slot.width)) pt")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)

                                                HStack(spacing: 4) {
                                                    ForEach(Array(slot.favoriteColors.prefix(6).enumerated()), id: \.offset) { _, hex in
                                                        Circle()
                                                            .fill(Color(hex: hex))
                                                            .frame(width: 11, height: 11)
                                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.6))
                                                    }
                                                }
                                            }
                                        } else {
                                            Text(utilitySubtitle(for: slot))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if editMode == .inactive {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onMove { indices, newOffset in
                        paletteStore.moveSlots(fromOffsets: indices, toOffset: newOffset)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    .onDelete { indices in
                        paletteStore.deleteSlots(atOffsets: indices)
                    }
                } header: {
                    Text("Herramientas (\(paletteStore.slots.count))")
                } footer: {
                    Text("Toca cualquier herramienta para elegir sus colores propios y su grosor exacto. Aparecerán tanto en la barra fija superior como en el arco al apretar el Apple Pencil Pro.")
                }

                // Add any missing tool type
                let addableKinds = DockToolKind.allCases.filter { paletteStore.canAdd(kind: $0) }
                if !addableKinds.isEmpty {
                    Section("Añadir herramienta") {
                        ForEach(addableKinds) { kind in
                            Button {
                                if let created = paletteStore.addSlot(kind: kind, isDarkPaper: isDarkPaper) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    if kind.isInking {
                                        editingSlotID = created.id
                                    }
                                }
                            } label: {
                                Label(kind.displayName, systemImage: kind.systemImage)
                                    .foregroundStyle(Color.primary)
                            }
                        }
                    }
                }

                Section("Escritura y trazos") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Suavizado de escritura")
                            Spacer()
                            Text(commandBus.strokeSmoothing < 0.01 ? "Desactivado" : "\(Int(round(commandBus.strokeSmoothing * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $commandBus.strokeSmoothing, in: 0.0...1.0, step: 0.05)
                        Text("Suaviza el temblor sutilmente sin perder la forma ni las esquinas de tu letra.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    Toggle(isOn: $commandBus.geometrySnapEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Modo geometría")
                            Text("Dibuja y mantén el Apple Pencil para perfeccionar líneas (redimensionables en vivo), círculos, óvalos, cuadrados y triángulos.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $commandBus.eraserAutoReturn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Goma auto-retorno")
                            Text("Vuelve automáticamente al bolígrafo anterior al levantar el Pencil.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showingResetConfirm = true
                    } label: {
                        Label("Restaurar paleta predeterminada", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("Paleta de Apple Pencil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode == .active ? "Hecho" : "Ordenar") {
                        withAnimation(.snappy(duration: 0.22)) {
                            editMode = (editMode == .active) ? .inactive : .active
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .navigationDestination(item: $editingSlotID) { slotID in
                if let slot = paletteStore.slots.first(where: { $0.id == slotID }) {
                    DockToolSlotEditorView(
                        slot: slot,
                        isDarkPaper: isDarkPaper,
                        canDelete: paletteStore.slots.count > 1,
                        onSave: { updated, needsRebuild in
                            paletteStore.updateSlot(updated, needsDockRebuild: needsRebuild)
                            onSlotPropertiesChanged(updated)
                        },
                        onApplyWidthToAllPens: { width in
                            paletteStore.applyWidthToAllPens(width)
                            if let refreshed = paletteStore.slots.first(where: { $0.id == slotID }) {
                                onSlotPropertiesChanged(refreshed)
                            }
                        },
                        onDelete: {
                            paletteStore.deleteSlot(id: slot.id)
                            editingSlotID = nil
                        }
                    )
                }
            }
            .onAppear {
                if !didApplyInitialSelection {
                    didApplyInitialSelection = true
                    if let kind = initialEditingKind,
                       let match = paletteStore.slot(forKind: kind) {
                        editingSlotID = match.id
                    }
                }
            }
            .alert("Restaurar paleta", isPresented: $showingResetConfirm) {
                Button("Cancelar", role: .cancel) {}
                Button("Restaurar", role: .destructive) {
                    paletteStore.resetToDefaults()
                }
            } message: {
                Text("Se volverá a la paleta 2D predeterminada (Bolígrafo clásico, Uniforme, Subrayador, Lazo y Goma).")
            }
        }
        .presentationDetents([.large])
    }

    private func utilitySubtitle(for slot: DockToolSlot) -> String {
        switch slot.kind {
        case .eraser:
            return slot.eraserIsVector ? "Trazo entero" : "Píxel · \(String(format: "%.1f", slot.width)) pt"
        case .lasso:
            return "Selección de trazos"
        case .ruler:
            return "Regla interactiva"
        default:
            return ""
        }
    }
}

private struct DockToolSlotEditorView: View {
    @State private var draft: DockToolSlot
    let isDarkPaper: Bool
    let canDelete: Bool
    let onSave: (DockToolSlot, Bool) -> Void
    let onApplyWidthToAllPens: (CGFloat) -> Void
    let onDelete: () -> Void

    @State private var selectedSwatchIndex: Int = 0
    @State private var widthText: String
    @State private var palettePreference: ColorPalettePreference = .auto
    @State private var appliedWidthFeedback = false
    @FocusState private var isWidthFocused: Bool

    init(
        slot: DockToolSlot,
        isDarkPaper: Bool,
        canDelete: Bool,
        onSave: @escaping (DockToolSlot, Bool) -> Void,
        onApplyWidthToAllPens: @escaping (CGFloat) -> Void,
        onDelete: @escaping () -> Void
    ) {
        _draft = State(initialValue: slot)
        _widthText = State(initialValue: String(format: "%.1f", slot.width))
        let initialIdx = slot.favoriteColors.firstIndex(where: {
            $0.caseInsensitiveCompare(slot.colorHex) == .orderedSame
        }) ?? 0
        _selectedSwatchIndex = State(initialValue: initialIdx)
        self.isDarkPaper = isDarkPaper
        self.canDelete = canDelete
        self.onSave = onSave
        self.onApplyWidthToAllPens = onApplyWidthToAllPens
        self.onDelete = onDelete
    }

    private var useDarkPalette: Bool {
        switch palettePreference {
        case .auto: return isDarkPaper
        case .darkOLED: return true
        case .lightPaper: return false
        }
    }

    private var currentEditingHex: String {
        if draft.favoriteColors.indices.contains(selectedSwatchIndex) {
            return draft.favoriteColors[selectedSwatchIndex]
        }
        return draft.colorHex
    }

    var body: some View {
        Form {
            // Dimension-2 Favorite Colors Manager for THIS tool
            if draft.kind.isInking {
                Section {
                    // Row of this tool's Dimension-2 swatches (tap to edit a swatch, + to add, - to remove)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(draft.favoriteColors.enumerated()), id: \.offset) { idx, hex in
                                let isSelected = (idx == selectedSwatchIndex)
                                Button {
                                    selectedSwatchIndex = idx
                                    draft.colorHex = hex
                                    onSave(draft, false)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 36, height: 36)
                                            .overlay(
                                                Circle().strokeBorder(
                                                    isSelected ? Color.white : Color.primary.opacity(0.28),
                                                    lineWidth: isSelected ? 3 : 1
                                                )
                                            )
                                        Text("\(idx + 1)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }

                            if draft.favoriteColors.count < 8 {
                                Button {
                                    let nextPreset = PenColorPreset.defaults[draft.favoriteColors.count % PenColorPreset.defaults.count]
                                    let newHex = nextPreset.hex(forDarkBackground: useDarkPalette)
                                    draft.favoriteColors.append(newHex)
                                    selectedSwatchIndex = draft.favoriteColors.count - 1
                                    draft.colorHex = newHex
                                    onSave(draft, false)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(Color.white.opacity(0.10))
                                            .frame(width: 36, height: 36)
                                            .overlay(
                                                Image(systemName: "plus")
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(Color.primary)
                                            )
                                        Text("Añadir")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    // Preset colors for the currently selected swatch slot
                    HStack {
                        Text("Cambiar color #\(selectedSwatchIndex + 1)")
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

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                        ForEach(PenColorPreset.defaults) { preset in
                            let hex = preset.hex(forDarkBackground: useDarkPalette)
                            let isMatch = currentEditingHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                setSelectedSwatchHex(hex)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 32, height: 32)
                                        .overlay(
                                            Circle().strokeBorder(
                                                isMatch ? Color.white : Color.primary.opacity(0.28),
                                                lineWidth: isMatch ? 3 : 1
                                            )
                                        )
                                    Text(preset.name.components(separatedBy: " ").first ?? preset.name)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    ColorPicker(
                        "Color exacto RGB (#\(selectedSwatchIndex + 1))",
                        selection: Binding(
                            get: { Color(hex: currentEditingHex) },
                            set: { setSelectedSwatchHex($0.hexString) }
                        ),
                        supportsOpacity: false
                    )

                    if draft.favoriteColors.count > 1 {
                        Button(role: .destructive) {
                            removeSelectedSwatch()
                        } label: {
                            Label("Quitar color #\(selectedSwatchIndex + 1)", systemImage: "minus.circle")
                        }
                    }
                } header: {
                    Text("Colores rápidos de \(draft.kind.displayName) (\(draft.favoriteColors.count))")
                } footer: {
                    Text("Toca un círculo arriba para editar su color, pulsa «Añadir» para sumar más colores (hasta 8) o quita los que no necesites.")
                }
            }

            // Eraser mode
            if draft.kind == .eraser {
                Section("Modo inicial de la goma") {
                    Picker("Modo", selection: $draft.eraserIsVector) {
                        Text("Trazo entero").tag(true)
                        Text("Específico (píxel)").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.eraserIsVector) { _, _ in
                        onSave(draft, true)
                    }
                }
            }

            // Exact Width Section
            if draft.kind.isInking || (draft.kind == .eraser && !draft.eraserIsVector) {
                Section("Grosor exacto (pt)") {
                    HStack(spacing: 10) {
                        Button {
                            stepWidth(by: -0.1)
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.down")
                                Text("0.1").monospacedDigit()
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 68, height: 36)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)

                        TextField("0.6", text: $widthText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.center)
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .focused($isWidthFocused)
                            .frame(height: 36)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                            .onSubmit { commitWidthText() }
                            .onChange(of: isWidthFocused) { _, focused in
                                if !focused { commitWidthText() }
                            }

                        Button {
                            stepWidth(by: 0.1)
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "chevron.up")
                                Text("0.1").monospacedDigit()
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 68, height: 36)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                    .padding(.vertical, 4)

                    Slider(
                        value: Binding(
                            get: { draft.width },
                            set: { val in
                                let stepped = round(val * 10) / 10
                                draft.width = stepped
                                widthText = String(format: "%.1f", stepped)
                                onSave(draft, false)
                            }
                        ),
                        in: draft.kind.widthRange
                    )

                    if let inkType = draft.kind.inkType, draft.width < inkType.validWidthRange.lowerBound {
                        Text("Apple PencilKit fija un mínimo real de \(String(format: "%.1f", inkType.validWidthRange.lowerBound)) pt para \(draft.kind.displayName.lowercased()). En «Bolígrafo uniforme» sí baja hasta 0.5 pt.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if draft.kind.isInking && draft.kind != .marker {
                        Button {
                            commitWidthText()
                            onApplyWidthToAllPens(draft.width)
                            appliedWidthFeedback = true
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                appliedWidthFeedback = false
                            }
                        } label: {
                            Label(
                                appliedWidthFeedback
                                    ? "Aplicado a todos los bolígrafos"
                                    : "Aplicar \(String(format: "%.1f", draft.width)) pt a todos los bolígrafos",
                                systemImage: appliedWidthFeedback ? "checkmark.circle.fill" : "wand.and.stars"
                            )
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(appliedWidthFeedback ? Color.green : Color.primary)
                        }
                    }
                }
            }

            // Opacity for highlighter
            if draft.kind == .marker {
                Section("Opacidad del subrayador") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Opacidad")
                            Spacer()
                            Text("\(Int(round(draft.opacity * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $draft.opacity, in: 0.15...1.0)
                            .onChange(of: draft.opacity) { _, _ in
                                onSave(draft, false)
                            }
                    }
                }
            }

            if canDelete {
                Section("Escritura y trazos") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Suavizado de escritura")
                            Spacer()
                            Text(commandBus.strokeSmoothing < 0.01 ? "Desactivado" : "\(Int(round(commandBus.strokeSmoothing * 100)))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $commandBus.strokeSmoothing, in: 0.0...1.0, step: 0.05)
                        Text("Suaviza el temblor sutilmente sin perder la forma ni las esquinas de tu letra.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    Toggle(isOn: $commandBus.geometrySnapEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Modo geometría")
                            Text("Dibuja y mantén el Apple Pencil para perfeccionar líneas (redimensionables en vivo), círculos, óvalos, cuadrados y triángulos.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $commandBus.eraserAutoReturn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Goma auto-retorno")
                            Text("Vuelve automáticamente al bolígrafo anterior al levantar el Pencil.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Quitar de la paleta", systemImage: "trash")
                    }
                }
            }
        }
        .navigationTitle(draft.kind.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            commitWidthText()
        }
    }

    private func setSelectedSwatchHex(_ hex: String) {
        if draft.favoriteColors.indices.contains(selectedSwatchIndex) {
            draft.favoriteColors[selectedSwatchIndex] = hex
        } else {
            draft.favoriteColors.append(hex)
            selectedSwatchIndex = draft.favoriteColors.count - 1
        }
        draft.colorHex = hex
        onSave(draft, false)
    }

    private func removeSelectedSwatch() {
        guard draft.favoriteColors.count > 1, draft.favoriteColors.indices.contains(selectedSwatchIndex) else { return }
        draft.favoriteColors.remove(at: selectedSwatchIndex)
        selectedSwatchIndex = min(selectedSwatchIndex, draft.favoriteColors.count - 1)
        draft.colorHex = draft.favoriteColors[selectedSwatchIndex]
        onSave(draft, false)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func stepWidth(by delta: CGFloat) {
        let range = draft.kind.widthRange
        let next = round((draft.width + delta) * 10) / 10
        let clamped = max(range.lowerBound, min(range.upperBound, next))
        draft.width = clamped
        widthText = String(format: "%.1f", clamped)
        onSave(draft, false)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func commitWidthText() {
        let normalized = widthText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let parsed = Double(normalized) {
            let range = draft.kind.widthRange
            let clamped = max(Double(range.lowerBound), min(Double(range.upperBound), parsed))
            draft.width = CGFloat(round(clamped * 10) / 10)
            onSave(draft, false)
        }
        widthText = String(format: "%.1f", draft.width)
    }
}
