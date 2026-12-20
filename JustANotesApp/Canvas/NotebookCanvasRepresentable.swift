import SwiftUI

struct NotebookCanvasRepresentable: UIViewControllerRepresentable {
    let notebookID: UUID
    let isActive: Bool
    let store: LibraryStore
    let commandBus: CanvasCommandBus
    let revision: Int

    func makeUIViewController(context: Context) -> NotebookCanvasController {
        NotebookCanvasController(
            notebookID: notebookID,
            store: store,
            commandBus: commandBus
        )
    }

    func updateUIViewController(_ uiViewController: NotebookCanvasController, context: Context) {
        uiViewController.syncFromSwiftUI(notebookID: notebookID, revision: revision, isActive: isActive)
    }
}
