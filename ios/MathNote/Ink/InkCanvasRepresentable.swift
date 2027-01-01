import SwiftUI

/// SwiftUI wrapper around the UIKit handwriting canvas (`InkCanvasView`).
///
/// State ownership: the controller owns the strokes; the canvas owns the in-flight touch and
/// commits finished strokes/erasures through `onCommit`. `token` (controller.canvasRevision)
/// only changes for external edits. Scrolling updates the active page without
/// triggering a jump; an explicit thumbnail tap increments `jump`.
struct InkCanvasRepresentable: UIViewRepresentable {
    let notebook: Notebook
    let token: Int
    let jump: Int
    let config: InkCanvasConfig
    let onCommit: (String, [InkStroke]) -> Void
    let onRead: (String, Bool) -> Void
    let onAppend: () -> Void
    let onZoom: (Int) -> Void
    let onSelection: (NotePage, Int, [CGPoint], CGFloat) -> Void
    let onPencilAction: (UIPencilPreferredAction) -> Void
    let onDrawingActive: (Bool) -> Void

    func makeUIView(context: Context) -> InkCanvasView {
        let view = InkCanvasView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: InkCanvasView, context: Context) {
        uiView.onCommitStrokes = onCommit
        uiView.onRead = onRead
        uiView.onAppend = onAppend
        uiView.onZoom = onZoom
        uiView.onSelection = onSelection
        uiView.onPencilAction = onPencilAction
        uiView.onDrawingActiveChange = onDrawingActive
        uiView.apply(config: config)
        uiView.sync(notebook: notebook, token: token, jump: jump)
    }
}
