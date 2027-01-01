import SwiftUI
import UIKit

/// Miniature page preview (page bar thumbnails, library cards, notebook covers).
/// Uses the same shared-core geometry as the live canvas, rendered through Core Graphics.
struct InkThumbnailView: UIViewRepresentable {
    let page: NotePage
    let paper: Paper

    func makeUIView(context: Context) -> InkThumbnailUIView {
        let view = InkThumbnailUIView()
        view.page = page
        view.paper = paper
        return view
    }

    func updateUIView(_ uiView: InkThumbnailUIView, context: Context) {
        uiView.paper = paper
        if uiView.page != page {
            uiView.page = page
        }
    }
}

final class InkThumbnailUIView: UIView {
    var paper: Paper = .plain {
        didSet { if paper != oldValue { setNeedsDisplay() } }
    }
    var page = NotePage.blank() {
        didSet {
            if page != oldValue { setNeedsDisplay() }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 1, bounds.height > 1 else { return }
        let pageWidth = CGFloat(max(1, page.width))
        let pageHeight = CGFloat(max(1, page.height))
        let scale = min(bounds.width / pageWidth, bounds.height / pageHeight)
        let offsetX = (bounds.width - pageWidth * scale) / 2
        let offsetY = (bounds.height - pageHeight * scale) / 2
        let boost = InkRenderer.thumbnailBoost(forScale: scale)

        ctx.saveGState()
        ctx.translateBy(x: offsetX, y: offsetY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.clip(to: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let size = CGSize(width: pageWidth, height: pageHeight)
        if let pdf = page.pdf.flatMap(PDFPaper.page) {
            PDFPaper.draw(pdf, in: ctx, size: size)
        } else {
            paper.draw(in: ctx, size: size, scale: scale, preview: true)
        }
        InkRenderer.drawPage(page, in: ctx, sizeBoost: boost)
        ctx.restoreGState()
    }
}

/// Live vector preview of the active brush drawn with the shared core, shown in the settings popover.
struct StrokePreview: UIViewRepresentable {
    let tool: InkBrush
    let colorHex: String
    let size: Double

    func makeUIView(context: Context) -> StrokePreviewUIView {
        let view = StrokePreviewUIView()
        view.apply(tool: tool, colorHex: colorHex, size: size)
        return view
    }

    func updateUIView(_ uiView: StrokePreviewUIView, context: Context) {
        uiView.apply(tool: tool, colorHex: colorHex, size: size)
    }
}

final class StrokePreviewUIView: UIView {
    private var tool: InkBrush = .pen
    private var colorHex: String = "#23262b"
    private var size: Double = 1.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(tool: InkBrush, colorHex: String, size: Double) {
        guard self.tool != tool || self.colorHex != colorHex || self.size != size else { return }
        self.tool = tool
        self.colorHex = colorHex
        self.size = size
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 40, bounds.height > 16 else { return }
        let height = Double(bounds.height)
        let margin = 24.0
        let usable = max(20, Double(bounds.width) - margin * 2)
        let sampleCount = 32
        var points: [InkPoint] = []
        points.reserveCapacity(sampleCount)
        for index in 0..<sampleCount {
            let t = Double(index) / Double(sampleCount - 1)
            let x = t * usable
            let y = height / 2 + sin(t * .pi * 2.2 + 0.35) * (height * 0.17)
            // A gentle swell so pressure-sensitive brushes (pen / fountain) show their taper.
            let swell = 0.5 - 0.5 * cos(t * .pi * 2.0)
            let ripple = 0.5 + 0.5 * sin(t * .pi * 3.0 + 0.6)
            let pressure = min(max(0.18 + 0.62 * swell + 0.2 * ripple, 0.08), 1.0)
            points.append(InkPoint(x: x, y: y, pressure: pressure, timestamp: t))
        }
        let commands = InkRenderer.rawCommands(tool: tool, size: size, points: points)
        ctx.saveGState()
        ctx.translateBy(x: margin, y: 0)
        ctx.clip(to: CGRect(x: -margin, y: 0, width: bounds.width, height: bounds.height))
        InkRenderer.fill(commands: commands, tool: tool, colorHex: colorHex, in: ctx)
        ctx.restoreGState()
    }
}
