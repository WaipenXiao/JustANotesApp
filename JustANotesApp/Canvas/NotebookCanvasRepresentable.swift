import SwiftUI

struct NotebookCanvasRepresentable: UIViewControllerRepresentable {
    let notebookID: UUID
    let isActive: Bool
    let store: LibraryStore
    let toolState: ToolState
    let commandBus: CanvasCommandBus

    // Observed properties passed explicitly so SwiftUI calls updateUIViewController immediately on any change
    let revision: Int
    let activeTool: DrawingToolKind
    let penColorHex: String
    let highlighterColorHex: String
    let currentWidth: CGFloat
    let eraserKind: EraserKind
    let eraserAutoReturn: Bool
    let drawOverPhotosMode: Bool
    let allowFingerDrawing: Bool

    func makeUIViewController(context: Context) -> NotebookCanvasController {
        NotebookCanvasController(
            notebookID: notebookID,
            store: store,
            toolState: toolState,
            commandBus: commandBus
        )
    }

    func updateUIViewController(_ uiViewController: NotebookCanvasController, context: Context) {
        uiViewController.syncFromSwiftUI(notebookID: notebookID, revision: revision, isActive: isActive)
    }
}
