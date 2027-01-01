import SwiftUI

/// Chooses between the notebook library and the editor.
struct RootView: View {
    @EnvironmentObject private var controller: NotebookController

    var body: some View {
        NavigationStack {
            LibraryView()
                .navigationDestination(isPresented: Binding(
                    get: { controller.currentNotebook != nil },
                    set: { if !$0 { controller.closeNotebook() } }
                )) {
                    if let notebook = controller.currentNotebook {
                        EditorView(notebook: notebook).id(notebook.id)
                    }
                }
        }
    }
}
