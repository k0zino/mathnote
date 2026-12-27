import SwiftUI

@main
struct MathNoteApp: App {
    @StateObject private var controller = NotebookController()
    @StateObject private var settings = ToolSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(controller)
                .environmentObject(settings)
                .tint(Theme.accent)
                .preferredColorScheme(.light)
        }
    }
}
