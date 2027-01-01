import SwiftUI
import CoreText

@main
struct MathNoteApp: App {
    @StateObject private var controller = NotebookController()
    @StateObject private var settings = ToolSettings()

    init() {
        if let url = Bundle.main.url(forResource: "AdwaitaSans-Regular", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(.adwaita(.body))
                .environmentObject(controller)
                .environmentObject(settings)
                .tint(Theme.accent)
        }
    }
}
