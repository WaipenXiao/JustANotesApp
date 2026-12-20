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

/// One giant floating Liquid Glass drop positioned OVER the left edge of the open notebook
/// so Apple Pencil strokes and paper subtly refract behind it (Apple Notes+ minimal aesthetic).
struct SidebarView: View {
    let store: LibraryStore
    let onCloseSidebar: () -> Void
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
        VStack(spacing: 0) {
            // Minimal floating header inside the giant Liquid Glass drop
            HStack(spacing: 10) {
                Text("JustANotesApp")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    folderToCreateParentID = nil
                    showingCreateFolder = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Nueva carpeta")

                Button {
                    onRequestNewNotebook(nil)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Nuevo cuaderno")

                Button(action: onCloseSidebar) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Ocultar panel")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Divider()
                .overlay(Color.white.opacity(0.10))
                .padding(.horizontal, 14)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 3) {
                    // Subtle header + root drop target
                    HStack {
                        Text("En mi iPad")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isRootDropTargeted {
                            Text("Soltar en raíz")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.18)))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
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
                                    withAnimation(.snappy(duration: 0.20)) {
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

                    // Invisible bottom drop target to pull a notebook out to root level
                    Color.clear
                        .frame(height: 56)
                        .frame(maxWidth: .infinity)
                        .overlay(
                            Group {
                                if isRootDropTargeted {
                                    Text("Soltar aquí para mover fuera de carpetas")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.85))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                        )
                                }
                            }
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
                .padding(.bottom, 14)
            }
        }
        .frame(width: 284)
        .frame(maxHeight: .infinity)
        .liquidGlassCard(cornerRadius: 28)
        .shadow(color: .black.opacity(0.45), radius: 24, x: 6, y: 10)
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
        HStack(spacing: 9) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 12)

            Image(systemName: isExpanded ? "folder.fill" : "folder")
                .foregroundStyle(folder.color)
                .font(.system(size: 15, weight: .medium))

            Text(folder.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if isDropTargeted {
                Text("Guardar")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(folder.color)
            } else if childCount > 0 {
                Text("\(childCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(folder.color.opacity(isDropTargeted ? 0.28 : 0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? folder.color.opacity(0.85) : folder.color.opacity(0.18),
                    lineWidth: isDropTargeted ? 1.5 : 0.6
                )
        )
        .padding(.leading, CGFloat(depth) * 16)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture(perform: onToggleExpand)
        .draggable("folder:\(folder.id.uuidString)") {
            Label(folder.name, systemImage: "folder.fill")
                .foregroundStyle(folder.color)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCapsule(tint: folder.color.opacity(0.20))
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

/// Minimal plain notebook row (NO individual Liquid Glass box per notebook, NO harsh blue accent).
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
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(notebook.paperConfig.backgroundColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.8)
                )
                .frame(width: 14, height: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(notebook.title)
                    .font(.subheadline.weight(isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.88))
                    .lineLimit(1)

                Text("\(notebook.paperConfig.paperSize.displayName) · \(notebook.paperConfig.layoutMode == .infiniteVertical ? "Infinito" : "\(notebook.pages.count) pág.")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? Color.white.opacity(0.14) : Color.clear)
        )
        .padding(.leading, CGFloat(depth) * 16 + 14)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture(perform: onTap)
        .draggable("notebook:\(notebook.id.uuidString)") {
            Label(notebook.title, systemImage: "doc.text")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCapsule()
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
