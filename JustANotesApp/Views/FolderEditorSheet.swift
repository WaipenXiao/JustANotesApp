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
    private let existingColorHex: String

    init(mode: Mode, store: LibraryStore) {
        self.mode = mode
        self.store = store
        switch mode {
        case .create:
            _name = State(initialValue: "")
            self.existingColorHex = "#FFFFFF"
        case .edit(let folder):
            _name = State(initialValue: folder.name)
            self.existingColorHex = folder.colorHex
        }
    }

    private var titleText: String {
        switch mode {
        case .create(let parentID):
            return parentID == nil ? "Nueva carpeta" : "Nueva subcarpeta"
        case .edit:
            return "Renombrar carpeta"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") {
                    TextField("Nombre de la carpeta", text: $name)
                        .submitLabel(.done)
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
                            store.createFolder(name: name, colorHex: existingColorHex, parentID: parentID)
                        case .edit(let folder):
                            store.updateFolder(id: folder.id, name: name, colorHex: existingColorHex)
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
                                .foregroundStyle(Color.primary)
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
