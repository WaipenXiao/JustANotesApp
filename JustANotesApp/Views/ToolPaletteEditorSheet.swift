import PencilKit
import SwiftUI
import UIKit

/// Native iPadOS 26 sheet to customize Apple's real `PKToolPicker` dock:
/// - Choose exact tools, unlimited pens/highlighters with individual colors & exact 0.1pt widths
/// - Drag to reorder tools in any exact sequence
/// - 1-tap duplicate any pen to build multi-color pen sets in seconds
struct ToolPaletteEditorSheet: View {
    let paletteStore: ToolPaletteStore
    let isDarkPaper: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var editingSlotID: UUID?
    @State private var editMode: EditMode = .inactive
    @State private var showingResetConfirm = false

    var body: some View {
        NavigationStack {
            List {
                // Live visual preview of the dock order
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(paletteStore.slots) { slot in
                                Button {
                                    if editMode == .inactive {
                                        editingSlotID = slot.id
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        ZStack {
                                            Circle()
                                                .fill(slot.kind.isInking
                                                      ? Color(hex: slot.colorHex).opacity(0.20)
                                                      : Color.white.opacity(0.10))
                                                .frame(width: 38, height: 38)
                                                .overlay(
                                                    Circle().strokeBorder(
                                                        slot.kind.isInking
                                                            ? Color(hex: slot.colorHex).opacity(0.85)
                                                            : Color.white.opacity(0.22),
                                                        lineWidth: 1.5
                                                    )
                                                )

                                            Image(systemName: slot.kind.systemImage)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(slot.kind.isInking ? Color(hex: slot.colorHex) : Color.primary)
                                        }

                                        Text(slot.kind.isInking ? String(format: "%.1f", slot.width) : slot.kind.shortName)
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 52)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    Text("Orden actual en la paleta")
                }

                // Editable, reorderable list of dock tools
                Section {
                    ForEach(paletteStore.slots) { slot in
                        HStack(spacing: 12) {
                            // Main tappable area to edit color, type, and exact width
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

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(slot.kind.displayName)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(Color.primary)

                                        Text(slotSubtitle(for: slot))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer(minLength: 4)

                                    if slot.kind.isInking {
                                        Circle()
                                            .fill(Color(hex: slot.colorHex))
                                            .frame(width: 18, height: 18)
                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if editMode == .inactive {
                                if slot.kind.allowsMultipleInstances {
                                    Button {
                                        if let copy = paletteStore.duplicateSlot(id: slot.id) {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            editingSlotID = copy.id
                                        }
                                    } label: {
                                        Image(systemName: "plus.square.on.square")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 32, height: 32)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Duplicar para otro color")
                                }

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
                    Text("Puedes añadir varios bolígrafos o subrayadores con colores y grosores distintos. Toca cualquier fila para editarla o pulsa «Ordenar» para moverlas.")
                }

                // Quick Add section
                Section("Añadir herramienta") {
                    Menu {
                        ForEach(DockToolKind.allCases.filter(\.isInking)) { kind in
                            Button {
                                if let created = paletteStore.addSlot(kind: kind, isDarkPaper: isDarkPaper) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    editingSlotID = created.id
                                }
                            } label: {
                                Label(kind.displayName, systemImage: kind.systemImage)
                            }
                        }
                    } label: {
                        Label("Añadir bolígrafo o subrayador…", systemImage: "plus.circle.fill")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.primary)
                    }

                    ForEach([DockToolKind.eraser, .lasso, .ruler], id: \.self) { utilKind in
                        if paletteStore.canAdd(kind: utilKind) {
                            Button {
                                _ = paletteStore.addSlot(kind: utilKind, isDarkPaper: isDarkPaper)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                Label("Añadir \(utilKind.displayName.lowercased())", systemImage: utilKind.systemImage)
                                    .foregroundStyle(Color.primary)
                            }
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
                        onSave: { updated in
                            paletteStore.updateSlot(updated)
                        },
                        onApplyWidthToAllPens: { width in
                            paletteStore.applyWidthToAllInkingSlots(width)
                        },
                        onDelete: {
                            paletteStore.deleteSlot(id: slot.id)
                            editingSlotID = nil
                        }
                    )
                }
            }
            .alert("Restaurar paleta", isPresented: $showingResetConfirm) {
                Button("Cancelar", role: .cancel) {}
                Button("Restaurar", role: .destructive) {
                    paletteStore.resetToDefaults()
                }
            } message: {
                Text("Se volverá a la paleta inicial (3 bolígrafos, caligrafía, subrayador, goma y lazo).")
            }
        }
        .presentationDetents([.large])
    }

    private func slotSubtitle(for slot: DockToolSlot) -> String {
        switch slot.kind {
        case .marker:
            return "\(String(format: "%.1f", slot.width)) pt · \(Int(round(slot.opacity * 100)))% opacidad"
        case .eraser:
            return slot.eraserIsVector ? "Trazo entero" : "Píxel · \(String(format: "%.1f", slot.width)) pt"
        case .lasso:
            return "Selección de trazos"
        case .ruler:
            return "Regla interactiva"
        default:
            return "\(String(format: "%.1f", slot.width)) pt · \(slot.colorHex.uppercased())"
        }
    }
}

private struct DockToolSlotEditorView: View {
    @State private var draft: DockToolSlot
    let isDarkPaper: Bool
    let canDelete: Bool
    let onSave: (DockToolSlot) -> Void
    let onApplyWidthToAllPens: (CGFloat) -> Void
    let onDelete: () -> Void

    @State private var widthText: String
    @State private var palettePreference: ColorPalettePreference = .auto
    @State private var appliedWidthFeedback = false
    @FocusState private var isWidthFocused: Bool

    init(
        slot: DockToolSlot,
        isDarkPaper: Bool,
        canDelete: Bool,
        onSave: @escaping (DockToolSlot) -> Void,
        onApplyWidthToAllPens: @escaping (CGFloat) -> Void,
        onDelete: @escaping () -> Void
    ) {
        _draft = State(initialValue: slot)
        _widthText = State(initialValue: String(format: "%.1f", slot.width))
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

    var body: some View {
        Form {
            // Tool Type (for inking slots allow switching between any inking style)
            if draft.kind.isInking {
                Section("Tipo de trazo") {
                    Picker("Herramienta", selection: $draft.kind) {
                        ForEach(DockToolKind.allCases.filter(\.isInking)) { kind in
                            Label(kind.displayName, systemImage: kind.systemImage).tag(kind)
                        }
                    }
                    .onChange(of: draft.kind) { _, newKind in
                        let clamped = max(newKind.widthRange.lowerBound, min(newKind.widthRange.upperBound, draft.width))
                        draft.width = clamped
                        widthText = String(format: "%.1f", clamped)
                        if newKind == .marker && draft.opacity >= 0.99 {
                            draft.opacity = 0.45
                        } else if newKind != .marker {
                            draft.opacity = 1.0
                        }
                        onSave(draft)
                    }
                }
            }

            // Color Picker Section (for inking tools)
            if draft.kind.isInking {
                Section {
                    HStack {
                        Text("Colores rápidos")
                            .font(.subheadline)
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
                            let isSelected = draft.colorHex.caseInsensitiveCompare(hex) == .orderedSame
                            Button {
                                draft.colorHex = hex
                                onSave(draft)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 34, height: 34)
                                        .overlay(
                                            Circle().strokeBorder(
                                                isSelected ? Color.white : Color.primary.opacity(0.28),
                                                lineWidth: isSelected ? 3 : 1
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
                        "Color exacto (RGB)",
                        selection: Binding(
                            get: { Color(hex: draft.colorHex) },
                            set: { newColor in
                                draft.colorHex = newColor.hexString
                                onSave(draft)
                            }
                        ),
                        supportsOpacity: false
                    )
                } header: {
                    Text("Color")
                }
            }

            // Eraser mode section
            if draft.kind == .eraser {
                Section("Modo inicial de la goma") {
                    Picker("Modo", selection: $draft.eraserIsVector) {
                        Text("Trazo entero").tag(true)
                        Text("Específico (píxel)").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.eraserIsVector) { _, _ in
                        onSave(draft)
                    }
                }
            }

            // Exact Width Section (for inking tools + bitmap eraser)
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

                        TextField("2.0", text: $widthText)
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
                                onSave(draft)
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
                                onSave(draft)
                            }
                    }
                }
            }

            if canDelete {
                Section {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Eliminar de la paleta", systemImage: "trash")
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

    private func stepWidth(by delta: CGFloat) {
        let range = draft.kind.widthRange
        let next = round((draft.width + delta) * 10) / 10
        let clamped = max(range.lowerBound, min(range.upperBound, next))
        draft.width = clamped
        widthText = String(format: "%.1f", clamped)
        onSave(draft)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func commitWidthText() {
        let normalized = widthText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let parsed = Double(normalized) {
            let range = draft.kind.widthRange
            let clamped = max(Double(range.lowerBound), min(Double(range.upperBound), parsed))
            draft.width = CGFloat(round(clamped * 10) / 10)
            onSave(draft)
        }
        widthText = String(format: "%.1f", draft.width)
    }
}
