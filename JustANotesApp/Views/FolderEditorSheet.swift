import SwiftUI

struct FolderEditorSheet: View {
    enum Mode {
        case create(parentID: UUID?)
        case edit(FolderItem)
    }

    let mode: Mode
    let store: LibraryStore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var colorHex: String

    init(mode: Mode, store: LibraryStore) {
        self.mode = mode
        self.store = store
        switch mode {
        case .create:
            _name = State(initialValue: "")
            _colorHex = State(initialValue: "#FFD60A")
        case .edit(let folder):
            _name = State(initialValue: folder.name)
            _colorHex = State(initialValue: folder.colorHex)
        }
    }

    private var titleText: String {
        switch mode {
        case .create(let parentID):
            return parentID == nil ? "Nueva carpeta" : "Nueva subcarpeta"
        case .edit:
            return "Editar carpeta"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") {
                    TextField("Nombre de la carpeta", text: $name)
                        .submitLabel(.done)
                }

                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                        ForEach(FolderItem.presetColors, id: \.hex) { preset in
                            let selected = preset.hex.caseInsensitiveCompare(colorHex) == .orderedSame
                            Button {
                                colorHex = preset.hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: preset.hex))
                                        .frame(width: 34, height: 34)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)

                    ColorPicker(
                        "Color personalizado",
                        selection: Binding(
                            get: { Color(hex: colorHex) },
                            set: { colorHex = $0.hexString }
                        ),
                        supportsOpacity: false
                    )
                }
            }
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        switch mode {
                        case .create(let parentID):
                            store.createFolder(name: name, colorHex: colorHex, parentID: parentID)
                        case .edit(let folder):
                            store.updateFolder(id: folder.id, name: name, colorHex: colorHex)
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

struct MoveDestinationSheet: View {
    let title: String
    /// When moving a folder, exclude itself and all its descendants.
    let excludedFolderID: UUID?
    let currentFolderID: UUID?
    let store: LibraryStore
    let onSelect: (UUID?) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    onSelect(nil)
                    dismiss()
                } label: {
                    HStack {
                        Label("Raíz (nivel principal)", systemImage: "tray")
                        Spacer()
                        if currentFolderID == nil {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }

                ForEach(validDestinations) { folder in
                    Button {
                        onSelect(folder.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder.name, systemImage: "folder.fill")
                                .foregroundStyle(folder.color)
                            Spacer()
                            if currentFolderID == folder.id {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
    }

    private var validDestinations: [FolderItem] {
        store.folders
            .filter { candidate in
                if let excludedFolderID, store.isDescendant(candidate.id, of: excludedFolderID) {
                    return false
                }
                return true
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
