import SwiftUI

/// SwiftUI wrapper around the UIKit handwriting canvas (`InkCanvasView`).
///
/// State ownership: the controller owns the strokes; the canvas owns the in-flight touch and
/// commits finished strokes/erasures through `onCommit`. `token` (controller.canvasRevision)
/// only changes for external edits (page switch, add/delete page, undo, redo, clear), which
/// tells the canvas to reload from the model.
struct InkCanvasRepresentable: UIViewRepresentable {
    let pageKey: String
    let page: NotePage
    let token: Int
    let config: InkCanvasConfig
    let onCommit: ([InkStroke]) -> Void
    let onDrawingActive: (Bool) -> Void

    func makeUIView(context: Context) -> InkCanvasView {
        let view = InkCanvasView()
        view.onCommitStrokes = onCommit
        view.onDrawingActiveChange = onDrawingActive
        view.apply(config: config)
        view.sync(page: page, pageKey: pageKey, token: token)
        return view
    }

    func updateUIView(_ uiView: InkCanvasView, context: Context) {
        uiView.onCommitStrokes = onCommit
        uiView.onDrawingActiveChange = onDrawingActive
        uiView.apply(config: config)
        uiView.sync(page: page, pageKey: pageKey, token: token)
    }
}
