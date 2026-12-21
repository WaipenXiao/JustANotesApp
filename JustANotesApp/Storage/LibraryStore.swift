import CoreGraphics
import Foundation
import Observation
import PencilKit
import UIKit

private struct LibrarySnapshot: Codable {
    var folders: [FolderItem]
    var notebooks: [Notebook]
    var openTabIDs: [UUID]
    var activeTabID: UUID?
    var expandedFolderIDs: [UUID]
    var lastCreatedPaperConfig: PaperConfig?
}

@Observable
final class LibraryStore {
    var folders: [FolderItem] = []
    var notebooks: [Notebook] = []
    var openTabIDs: [UUID] = []
    var activeTabID: UUID?
    var expandedFolderIDs: Set<UUID> = []
    var selectedFolderID: UUID? = nil
    var lastCreatedPaperConfig: PaperConfig?

    var defaultNewNotebookPaperConfig: PaperConfig {
        if let saved = lastCreatedPaperConfig {
            return saved
        }
        if let latest = notebooks.max(by: { $0.createdAt < $1.createdAt }) {
            return latest.paperConfig
        }
        return PaperConfig()
    }

    /// Incremented whenever external actions (e.g. photo insertion or paper config update) need canvas refresh.
    var canvasRevision: Int = 0

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private var saveWorkItem: DispatchWorkItem?

    var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var libraryIndexURL: URL {
        documentsURL.appendingPathComponent("library.json")
    }

    private var notebooksRootURL: URL {
        documentsURL.appendingPathComponent("Notebooks", isDirectory: true)
    }

    var exportsURL: URL {
        documentsURL.appendingPathComponent("Exports", isDirectory: true)
    }

    init() {
        ensureBaseDirectories()
        loadLibrary()
        if folders.isEmpty && notebooks.isEmpty {
            seedInitialWorkspace()
        }
    }

    // MARK: - Directory Helpers

    private func ensureBaseDirectories() {
        try? fileManager.createDirectory(at: notebooksRootURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: exportsURL, withIntermediateDirectories: true)
    }

    func notebookDirectory(for notebookID: UUID) -> URL {
        notebooksRootURL.appendingPathComponent(notebookID.uuidString, isDirectory: true)
    }

    private func pagesDirectory(for notebookID: UUID) -> URL {
        notebookDirectory(for: notebookID).appendingPathComponent("pages", isDirectory: true)
    }

    private func assetsDirectory(for notebookID: UUID) -> URL {
        notebookDirectory(for: notebookID).appendingPathComponent("assets", isDirectory: true)
    }

    // MARK: - Persistence

    private func loadLibrary() {
        guard let data = try? Data(contentsOf: libraryIndexURL),
              let snapshot = try? decoder.decode(LibrarySnapshot.self, from: data)
        else { return }
        self.folders = snapshot.folders
        self.notebooks = snapshot.notebooks
        let validNotebookIDs = Set(snapshot.notebooks.map(\.id))
        self.openTabIDs = snapshot.openTabIDs.filter { validNotebookIDs.contains($0) }
        if let active = snapshot.activeTabID, self.openTabIDs.contains(active) {
            self.activeTabID = active
        } else {
            self.activeTabID = self.openTabIDs.first
        }
        self.expandedFolderIDs = Set(snapshot.expandedFolderIDs)
        self.lastCreatedPaperConfig = snapshot.lastCreatedPaperConfig
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveLibraryImmediately()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
    }

    func saveLibraryImmediately() {
        saveWorkItem?.cancel()
        ensureBaseDirectories()
        let snapshot = LibrarySnapshot(
            folders: folders,
            notebooks: notebooks,
            openTabIDs: openTabIDs,
            activeTabID: activeTabID,
            expandedFolderIDs: Array(expandedFolderIDs),
            lastCreatedPaperConfig: lastCreatedPaperConfig
        )
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: libraryIndexURL, options: .atomic)
        }
    }

    private func seedInitialWorkspace() {
        let folder = createFolder(name: "General", colorHex: "#FFD60A", parentID: nil)
        expandedFolderIDs.insert(folder.id)
        let config = PaperConfig(
            backgroundColorHex: "#000000",
            paperSize: .a4,
            layoutMode: .paginated,
            ruledLines: RuledLinesConfig(enabled: true, colorHex: "#FFFFFF", opacity: 0.14, spacing: 28)
        )
        let notebook = createNotebook(title: "Cuaderno 1", folderID: folder.id, paperConfig: config)
        openNotebook(notebook.id)
        saveLibraryImmediately()
    }

    // MARK: - Folder Queries & CRUD

    func childFolders(of parentID: UUID?) -> [FolderItem] {
        folders
            .filter { $0.parentID == parentID }
            .sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    func notebooks(in folderID: UUID?) -> [Notebook] {
        notebooks
            .filter { $0.folderID == folderID }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Counts only final notebooks inside `folderID` (recursively across subfolders; subfolders themselves count as 0).
    func totalNotebookCount(in folderID: UUID) -> Int {
        var visited: Set<UUID> = [folderID]
        var queue: [UUID] = [folderID]
        var count = 0
        while !queue.isEmpty {
            let current = queue.removeFirst()
            count += notebooks.filter { $0.folderID == current }.count
            for child in folders where child.parentID == current && !visited.contains(child.id) {
                visited.insert(child.id)
                queue.append(child.id)
            }
        }
        return count
    }

    func folder(by id: UUID?) -> FolderItem? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    func notebook(by id: UUID?) -> Notebook? {
        guard let id else { return nil }
        return notebooks.first { $0.id == id }
    }

    var activeNotebook: Notebook? {
        notebook(by: activeTabID)
    }

    func isExpanded(_ folderID: UUID) -> Bool {
        expandedFolderIDs.contains(folderID)
    }

    func toggleExpanded(_ folderID: UUID) {
        if expandedFolderIDs.contains(folderID) {
            expandedFolderIDs.remove(folderID)
        } else {
            expandedFolderIDs.insert(folderID)
        }
        scheduleSave()
    }

    @discardableResult
    func createFolder(name: String, colorHex: String, parentID: UUID?) -> FolderItem {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Nueva carpeta" : trimmed
        let siblings = childFolders(of: parentID)
        let folder = FolderItem(
            name: finalName,
            colorHex: colorHex,
            parentID: parentID,
            sortOrder: (siblings.map(\.sortOrder).max() ?? -1) + 1
        )
        folders.append(folder)
        if let parentID {
            expandedFolderIDs.insert(parentID)
        }
        expandedFolderIDs.insert(folder.id)
        saveLibraryImmediately()
        return folder
    }

    func updateFolder(id: UUID, name: String, colorHex: String) {
        guard let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            folders[idx].name = trimmed
        }
        folders[idx].colorHex = colorHex
        saveLibraryImmediately()
    }

    func isDescendant(_ candidateID: UUID, of ancestorID: UUID) -> Bool {
        if candidateID == ancestorID { return true }
        var current = folder(by: candidateID)?.parentID
        var guardCount = 0
        while let parent = current, guardCount < 100 {
            if parent == ancestorID { return true }
            current = folder(by: parent)?.parentID
            guardCount += 1
        }
        return false
    }

    func moveFolder(id: UUID, toParentID newParentID: UUID?) {
        if let newParentID, isDescendant(newParentID, of: id) {
            return
        }
        guard let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[idx].parentID = newParentID
        if let newParentID {
            expandedFolderIDs.insert(newParentID)
        }
        saveLibraryImmediately()
    }

    func deleteFolder(id: UUID) {
        // Recursively collect descendant folder IDs
        var toDeleteFolders: Set<UUID> = [id]
        var frontier: [UUID] = [id]
        while !frontier.isEmpty {
            let current = frontier.removeFirst()
            let children = folders.filter { $0.parentID == current }.map(\.id)
            for child in children where !toDeleteFolders.contains(child) {
                toDeleteFolders.insert(child)
                frontier.append(child)
            }
        }
        let notebooksToDelete = notebooks.filter { nb in
            guard let fid = nb.folderID else { return false }
            return toDeleteFolders.contains(fid)
        }
        for nb in notebooksToDelete {
            deleteNotebook(id: nb.id)
        }
        folders.removeAll { toDeleteFolders.contains($0.id) }
        expandedFolderIDs.subtract(toDeleteFolders)
        if let selectedFolderID, toDeleteFolders.contains(selectedFolderID) {
            self.selectedFolderID = nil
        }
        saveLibraryImmediately()
    }

    // MARK: - Notebook CRUD & Tabs

    @discardableResult
    func createNotebook(title: String, folderID: UUID?, paperConfig: PaperConfig) -> Notebook {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Sin título" : trimmed
        let notebook = Notebook(title: finalTitle, folderID: folderID, paperConfig: paperConfig)
        notebooks.append(notebook)
        lastCreatedPaperConfig = paperConfig
        try? fileManager.createDirectory(at: pagesDirectory(for: notebook.id), withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: assetsDirectory(for: notebook.id), withIntermediateDirectories: true)
        if let folderID {
            expandedFolderIDs.insert(folderID)
        }
        openNotebook(notebook.id)
        saveLibraryImmediately()
        return notebook
    }

    func renameNotebook(id: UUID, newTitle: String) {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        notebooks[idx].title = trimmed
        notebooks[idx].updatedAt = Date()
        saveLibraryImmediately()
    }

    func moveNotebook(id: UUID, toFolderID folderID: UUID?) {
        guard let idx = notebooks.firstIndex(where: { $0.id == id }) else { return }
        notebooks[idx].folderID = folderID
        notebooks[idx].updatedAt = Date()
        if let folderID {
            expandedFolderIDs.insert(folderID)
        }
        saveLibraryImmediately()
    }

    func updatePaperConfig(for notebookID: UUID, config: PaperConfig) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }) else { return }
        let oldConfig = notebooks[idx].paperConfig
        notebooks[idx].paperConfig = config

        if config.layoutMode == .paginated {
            let targetHeight = config.paperSize.pointSize.height
            for pIdx in notebooks[idx].pages.indices {
                notebooks[idx].pages[pIdx].height = targetHeight
            }
        } else if oldConfig.layoutMode == .paginated && config.layoutMode == .infiniteVertical {
            // Ensure first page is tall enough for continuous vertical scrolling
            let minHeight = config.paperSize.pointSize.height * 2.0
            if !notebooks[idx].pages.isEmpty {
                notebooks[idx].pages[0].height = max(notebooks[idx].pages[0].height, minHeight)
            }
        }
        notebooks[idx].updatedAt = Date()
        canvasRevision += 1
        saveLibraryImmediately()
    }

    func deleteNotebook(id: UUID) {
        notebooks.removeAll { $0.id == id }
        closeTab(id)
        try? fileManager.removeItem(at: notebookDirectory(for: id))
        saveLibraryImmediately()
    }

    func openNotebook(_ id: UUID) {
        guard notebooks.contains(where: { $0.id == id }) else { return }
        if !openTabIDs.contains(id) {
            openTabIDs.append(id)
        }
        activeTabID = id
        scheduleSave()
    }

    func closeTab(_ id: UUID) {
        guard let idx = openTabIDs.firstIndex(of: id) else { return }
        openTabIDs.remove(at: idx)
        if activeTabID == id {
            if openTabIDs.isEmpty {
                activeTabID = nil
            } else {
                let nextIdx = min(idx, openTabIDs.count - 1)
                activeTabID = openTabIDs[nextIdx]
            }
        }
        scheduleSave()
    }

    // MARK: - Pages, Drawings & Images

    @discardableResult
    func appendPage(to notebookID: UUID) -> NotePageMetadata? {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }) else { return nil }
        let pageHeight = notebooks[idx].paperConfig.paperSize.pointSize.height
        let newPage = NotePageMetadata(height: pageHeight)
        notebooks[idx].pages.append(newPage)
        notebooks[idx].updatedAt = Date()
        canvasRevision += 1
        saveLibraryImmediately()
        return newPage
    }

    func deletePage(notebookID: UUID, pageID: UUID) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }),
              notebooks[idx].pages.count > 1,
              let pIdx = notebooks[idx].pages.firstIndex(where: { $0.id == pageID })
        else { return }
        let removed = notebooks[idx].pages.remove(at: pIdx)
        let drawingFile = pagesDirectory(for: notebookID).appendingPathComponent("\(removed.id.uuidString).drawing")
        try? fileManager.removeItem(at: drawingFile)
        notebooks[idx].updatedAt = Date()
        canvasRevision += 1
        saveLibraryImmediately()
    }

    func expandInfinitePageHeight(notebookID: UUID, pageID: UUID, newHeight: CGFloat) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }),
              let pIdx = notebooks[idx].pages.firstIndex(where: { $0.id == pageID })
        else { return }
        guard newHeight > notebooks[idx].pages[pIdx].height else { return }
        notebooks[idx].pages[pIdx].height = newHeight
        notebooks[idx].updatedAt = Date()
        scheduleSave()
    }

    func setInfinitePageHeight(notebookID: UUID, pageID: UUID, newHeight: CGFloat) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }),
              let pIdx = notebooks[idx].pages.firstIndex(where: { $0.id == pageID })
        else { return }
        notebooks[idx].pages[pIdx].height = newHeight
        scheduleSave()
    }

    func loadDrawing(notebookID: UUID, pageID: UUID) -> PKDrawing {
        let url = pagesDirectory(for: notebookID).appendingPathComponent("\(pageID.uuidString).drawing")
        guard let data = try? Data(contentsOf: url),
              let drawing = try? PKDrawing(data: data)
        else {
            return PKDrawing()
        }
        return drawing
    }

    func saveDrawing(_ drawing: PKDrawing, notebookID: UUID, pageID: UUID) {
        let dir = pagesDirectory(for: notebookID)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(pageID.uuidString).drawing")
        let data = drawing.dataRepresentation()
        try? data.write(to: url, options: .atomic)
        if let idx = notebooks.firstIndex(where: { $0.id == notebookID }) {
            notebooks[idx].updatedAt = Date()
        }
        scheduleSave()
    }

    func saveImageAsset(_ image: UIImage, for notebookID: UUID) -> String? {
        let dir = assetsDirectory(for: notebookID)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let filename = "\(UUID().uuidString).jpg"
        let url = dir.appendingPathComponent(filename)
        guard let data = image.jpegData(compressionQuality: 0.90) ?? image.pngData() else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    func loadImageAsset(filename: String, notebookID: UUID) -> UIImage? {
        let url = assetsDirectory(for: notebookID).appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func updatePageImages(_ images: [CanvasImageItem], notebookID: UUID, pageID: UUID) {
        guard let idx = notebooks.firstIndex(where: { $0.id == notebookID }),
              let pIdx = notebooks[idx].pages.firstIndex(where: { $0.id == pageID })
        else { return }
        notebooks[idx].pages[pIdx].images = images
        notebooks[idx].updatedAt = Date()
        scheduleSave()
    }
}
