import SwiftUI

/// Chooses between the notebook library and the editor.
struct RootView: View {
    @EnvironmentObject private var controller: NotebookController

    var body: some View {
        ZStack {
            Theme.desk.ignoresSafeArea()

            if let notebook = controller.currentNotebook {
                EditorView(notebook: notebook)
                    .transition(.opacity)
            } else {
                LibraryView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: controller.currentNotebook?.id)
    }
}
