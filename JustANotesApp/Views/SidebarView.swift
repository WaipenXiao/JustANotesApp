import SwiftUI
import UIKit

private enum SidebarNodeKind {
    case folder(FolderItem, childCount: Int)
    case notebook(Notebook)
}

private struct SidebarVisibleRow: Identifiable {
    let id: String
    let depth: Int
    let kind: SidebarNodeKind
}

struct SidebarView: View {
    let store: LibraryStore
    let onRequestNewNotebook: (UUID?) -> Void
    let onRequestExportPDF: (Notebook) -> Void

    @State private var folderToCreateParentID: UUID?
    @State private var showingCreateFolder = false
    @State private var folderToEdit: FolderItem?
    @State private var folderToMove: FolderItem?
    @State private var folderToDelete: FolderItem?

    @State private var notebookToRename: Notebook?
    @State private var renameNotebookText: String = ""
    @State private var notebookToMove: Notebook?
    @State private var notebookToDelete: Notebook?

    @State private var isRootDropTargeted = false

    private var visibleRows: [SidebarVisibleRow] {
        var result: [SidebarVisibleRow] = []

        func appendChildren(of parentID: UUID?, depth: Int) {
            guard depth < 24 else { return }
            let folders = store.childFolders(of: parentID)
            for folder in folders {
                let subCount = store.childFolders(of: folder.id).count + store.notebooks(in: folder.id).count
                result.append(SidebarVisibleRow(
                    id: "folder-\(folder.id.uuidString)",
                    depth: depth,
                    kind: .folder(folder, childCount: subCount)
                ))
                if store.isExpanded(folder.id) {
                    appendChildren(of: folder.id, depth: depth + 1)
                }
            }

            let notebooks = store.notebooks(in: parentID)
            for nb in notebooks {
                result.append(SidebarVisibleRow(
                    id: "notebook-\(nb.id.uuidString)",
                    depth: depth,
                    kind: .notebook(nb)
                ))
            }
        }

        appendChildren(of: nil, depth: 0)
        return result
    }

    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 6) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    // Section header + Root drop target
                    HStack {
                        Text("BIBLIOTECA")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isRootDropTargeted {
                            Label("Soltar en raíz", systemImage: "tray.and.arrow.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .liquidGlassCapsule(tint: Color.accentColor.opacity(0.22))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in
                        handleDrop(payloads: items, targetFolderID: nil)
                    } isTargeted: { targeted in
                        withAnimation(.snappy(duration: 0.16)) {
                            isRootDropTargeted = targeted
                        }
                    }

                    ForEach(visibleRows) { row in
                        switch row.kind {
                        case .folder(let folder, let childCount):
                            FolderSidebarRow(
                                folder: folder,
                                depth: row.depth,
                                childCount: childCount,
                                isExpanded: store.isExpanded(folder.id),
                                onToggleExpand: {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        store.toggleExpanded(folder.id)
                                    }
                                },
                                onDropPayload: { payloads in
                                    handleDrop(payloads: payloads, targetFolderID: folder.id)
                                },
                                onNewNotebookHere: { onRequestNewNotebook(folder.id) },
                                onNewSubfolder: {
                                    folderToCreateParentID = folder.id
                                    showingCreateFolder = true
                                },
                                onEdit: { folderToEdit = folder },
                                onMove: { folderToMove = folder },
                                onDelete: { folderToDelete = folder }
                            )

                        case .notebook(let notebook):
                            NotebookSidebarRow(
                                notebook: notebook,
                                isActive: store.activeTabID == notebook.id,
                                depth: row.depth,
                                onTap: { store.openNotebook(notebook.id) },
                                onRename: {
                                    notebookToRename = notebook
                                    renameNotebookText = notebook.title
                                },
                                onMove: { notebookToMove = notebook },
                                onExportPDF: { onRequestExportPDF(notebook) },
                                onDelete: { notebookToDelete = notebook }
                            )
                        }
                    }

                    // Bottom root drop zone so dragging a notebook OUT of any folder is effortless
                    HStack {
                        Spacer()
                        Label(
                            isRootDropTargeted ? "Suelta para sacar a la raíz" : "Arrastra cuadernos sobre cualquier carpeta",
                            systemImage: isRootDropTargeted ? "tray.and.arrow.down.fill" : "hand.draw"
                        )
                        .font(.caption2)
                        .foregroundStyle(isRootDropTargeted ? Color.accentColor : Color.secondary.opacity(0.65))
                        Spacer()
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isRootDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                            )
                    )
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in
                        handleDrop(payloads: items, targetFolderID: nil)
                    } isTargeted: { targeted in
                        withAnimation(.snappy(duration: 0.16)) {
                            isRootDropTargeted = targeted
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 24)
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("JustANotesApp")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    folderToCreateParentID = nil
                    showingCreateFolder = true
                } label: {
                    Label("Nueva carpeta", systemImage: "folder.badge.plus")
                }

                Button {
                    onRequestNewNotebook(nil)
                } label: {
                    Label("Nuevo cuaderno", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingCreateFolder) {
            FolderEditorSheet(
                mode: .create(parentID: folderToCreateParentID),
                store: store
            )
        }
        .sheet(item: $folderToEdit) { folder in
            FolderEditorSheet(mode: .edit(folder), store: store)
        }
        .sheet(item: $folderToMove) { folder in
            MoveDestinationSheet(
                title: "Mover \"\(folder.name)\"",
                excludedFolderID: folder.id,
                currentFolderID: folder.parentID,
                store: store
            ) { destinationID in
                store.moveFolder(id: folder.id, toParentID: destinationID)
            }
        }
        .sheet(item: $notebookToMove) { nb in
            MoveDestinationSheet(
                title: "Mover \"\(nb.title)\"",
                excludedFolderID: nil,
                currentFolderID: nb.folderID,
                store: store
            ) { destinationID in
                store.moveNotebook(id: nb.id, toFolderID: destinationID)
            }
        }
        .alert("Renombrar cuaderno", isPresented: Binding(
            get: { notebookToRename != nil },
            set: { if !$0 { notebookToRename = nil } }
        )) {
            TextField("Nombre del cuaderno", text: $renameNotebookText)
            Button("Cancelar", role: .cancel) { notebookToRename = nil }
            Button("Guardar") {
                if let nb = notebookToRename {
                    store.renameNotebook(id: nb.id, newTitle: renameNotebookText)
                }
                notebookToRename = nil
            }
        }
        .alert("Eliminar carpeta", isPresented: Binding(
            get: { folderToDelete != nil },
            set: { if !$0 { folderToDelete = nil } }
        )) {
            Button("Cancelar", role: .cancel) { folderToDelete = nil }
            Button("Eliminar todo", role: .destructive) {
                if let folder = folderToDelete {
                    store.deleteFolder(id: folder.id)
                }
                folderToDelete = nil
            }
        } message: {
            if let folder = folderToDelete {
                Text("Se eliminará \"\(folder.name)\" junto con todas sus subcarpetas y cuadernos.")
            }
        }
        .alert("Eliminar cuaderno", isPresented: Binding(
            get: { notebookToDelete != nil },
            set: { if !$0 { notebookToDelete = nil } }
        )) {
            Button("Cancelar", role: .cancel) { notebookToDelete = nil }
            Button("Eliminar", role: .destructive) {
                if let nb = notebookToDelete {
                    store.deleteNotebook(id: nb.id)
                }
                notebookToDelete = nil
            }
        } message: {
            if let nb = notebookToDelete {
                Text("Se eliminará permanentemente \"\(nb.title)\".")
            }
        }
    }

    private func handleDrop(payloads: [String], targetFolderID: UUID?) -> Bool {
        guard let payload = payloads.first else { return false }
        if payload.hasPrefix("notebook:"),
           let id = UUID(uuidString: String(payload.dropFirst("notebook:".count))) {
            withAnimation(.snappy) {
                store.moveNotebook(id: id, toFolderID: targetFolderID)
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            return true
        }
        if payload.hasPrefix("folder:"),
           let id = UUID(uuidString: String(payload.dropFirst("folder:".count))),
           id != targetFolderID {
            withAnimation(.snappy) {
                store.moveFolder(id: id, toParentID: targetFolderID)
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            return true
        }
        return false
    }
}

private struct FolderSidebarRow: View {
    let folder: FolderItem
    let depth: Int
    let childCount: Int
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onDropPayload: ([String]) -> Bool
    let onNewNotebookHere: () -> Void
    let onNewSubfolder: () -> Void
    let onEdit: () -> Void
    let onMove: () -> Void
    let onDelete: () -> Void

    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 14)

            ZStack {
                Circle()
                    .fill(folder.color.opacity(0.22))
                    .frame(width: 28, height: 28)
                Image(systemName: isExpanded ? "folder.fill" : "folder")
                    .foregroundStyle(folder.color)
                    .font(.system(size: 13.5, weight: .semibold))
            }

            Text(folder.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isDropTargeted {
                Text("Guardar aquí")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(folder.color)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(folder.color.opacity(0.20)))
            } else if childCount > 0 {
                Text("\(childCount)")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .liquidGlassCard(
            cornerRadius: 14,
            interactive: true,
            tint: isDropTargeted ? folder.color.opacity(0.32) : folder.color.opacity(0.08)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isDropTargeted ? folder.color : Color.clear, lineWidth: 2)
        )
        .padding(.leading, CGFloat(depth) * 16)
        .onTapGesture(perform: onToggleExpand)
        .draggable("folder:\(folder.id.uuidString)") {
            Label(folder.name, systemImage: "folder.fill")
                .foregroundStyle(folder.color)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .liquidGlassCapsule(tint: folder.color.opacity(0.22))
        }
        .dropDestination(for: String.self) { items, _ in
            onDropPayload(items)
        } isTargeted: { targeted in
            withAnimation(.snappy(duration: 0.16)) {
                isDropTargeted = targeted
            }
        }
        .contextMenu {
            Button(action: onNewNotebookHere) {
                Label("Nuevo cuaderno aquí", systemImage: "doc.badge.plus")
            }

            Button(action: onNewSubfolder) {
                Label("Nueva subcarpeta", systemImage: "folder.badge.plus")
            }

            Divider()

            Button(action: onEdit) {
                Label("Renombrar y color", systemImage: "paintbrush")
            }

            Button(action: onMove) {
                Label("Mover carpeta…", systemImage: "arrow.up.right.square")
            }

            Divider()

            Button(role: .destructive, action: onDelete) {
                Label("Eliminar carpeta", systemImage: "trash")
            }
        }
    }
}

private struct NotebookSidebarRow: View {
    let notebook: Notebook
    let isActive: Bool
    let depth: Int
    let onTap: () -> Void
    let onRename: () -> Void
    let onMove: () -> Void
    let onExportPDF: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            // Miniature paper thumbnail with subtle lines
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(notebook.paperConfig.backgroundColor)
                if notebook.paperConfig.ruledLines.enabled {
                    VStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in
                            Rectangle()
                                .fill(Color(hex: notebook.paperConfig.ruledLines.colorHex, opacity: max(0.25, notebook.paperConfig.ruledLines.opacity)))
                                .frame(height: 0.7)
                                .padding(.horizontal, 3)
                        }
                    }
                }
            }
            .frame(width: 18, height: 24)
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.32), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 1.5) {
                Text(notebook.title)
                    .font(.subheadline.weight(isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(notebook.paperConfig.paperSize.displayName)
                    Text("·")
                    Text(notebook.paperConfig.layoutMode == .infiniteVertical ? "Infinito" : "\(notebook.pages.count) pág.")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if isActive {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(
            Group {
                if isActive {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.clear)
                        .liquidGlassCard(cornerRadius: 12, tint: Color.accentColor.opacity(0.22))
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                }
            }
        )
        .padding(.leading, CGFloat(depth) * 16 + 12)
        .onTapGesture(perform: onTap)
        .draggable("notebook:\(notebook.id.uuidString)") {
            Label(notebook.title, systemImage: "book.closed.fill")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .liquidGlassCapsule(tint: Color.accentColor.opacity(0.28))
        }
        .contextMenu {
            Button(action: onRename) {
                Label("Renombrar", systemImage: "pencil")
            }
            Button(action: onMove) {
                Label("Mover a carpeta…", systemImage: "folder")
            }
            Button(action: onExportPDF) {
                Label("Exportar a PDF", systemImage: "square.and.arrow.up")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("Eliminar cuaderno", systemImage: "trash")
            }
        }
    }
}
