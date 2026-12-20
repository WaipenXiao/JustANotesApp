import CoreGraphics
import Foundation

struct NotePageMetadata: Identifiable, Codable, Hashable {
    var id: UUID
    /// Page height in points. For paginated mode this matches `paperSize.pointSize.height`.
    /// For infiniteVertical mode this dynamically grows downward as the user writes.
    var height: CGFloat
    var images: [CanvasImageItem]

    init(
        id: UUID = UUID(),
        height: CGFloat,
        images: [CanvasImageItem] = []
    ) {
        self.id = id
        self.height = height
        self.images = images
    }
}

struct Notebook: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var folderID: UUID?
    var paperConfig: PaperConfig
    var pages: [NotePageMetadata]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        folderID: UUID? = nil,
        paperConfig: PaperConfig = PaperConfig(),
        pages: [NotePageMetadata]? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.folderID = folderID
        self.paperConfig = paperConfig
        if let pages, !pages.isEmpty {
            self.pages = pages
        } else {
            let initialHeight: CGFloat = paperConfig.layoutMode == .infiniteVertical
                ? paperConfig.paperSize.pointSize.height * 2.0
                : paperConfig.paperSize.pointSize.height
            self.pages = [NotePageMetadata(height: initialHeight)]
        }
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
