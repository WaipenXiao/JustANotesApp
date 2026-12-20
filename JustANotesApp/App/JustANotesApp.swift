import SwiftUI

@main
struct JustANotesAppMain: App {
    var body: some Scene {
        WindowGroup {
            RootWorkspaceView()
                .preferredColorScheme(.dark)
        }
    }
}
