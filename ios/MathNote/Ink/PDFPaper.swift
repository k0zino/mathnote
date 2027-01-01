import UIKit

enum PDFImportError: LocalizedError {
    case locked, invalid, tooLarge

    var errorDescription: String? {
        switch self {
        case .locked: return "这份 PDF 有密码保护。请先解锁后再导入。"
        case .invalid: return "无法读取这份 PDF，请检查文件是否完整。"
        case .tooLarge: return "请使用不超过 200 MB、2000 页的 PDF。"
        }
    }
}

/// Keep the original file local. Only the page on screen and visible thumbnails
/// are drawn; no raster copies are embedded in the notebook JSON.
enum PDFPaper {
    private static let cache: NSCache<NSUUID, CGPDFDocument> = {
        let cache = NSCache<NSUUID, CGPDFDocument>()
        cache.countLimit = 4
        return cache
    }()

    static func prepare(_ url: URL, store: NotebookStore = NotebookStore()) throws -> Notebook {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let id = UUID()
        guard let copy = store.pdfURL(for: id.uuidString) else { throw PDFImportError.invalid }
        if let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 200 * 1024 * 1024 {
            throw PDFImportError.tooLarge
        }
        try FileManager.default.copyItem(at: url, to: copy)
        do {
            if let bytes = try copy.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 200 * 1024 * 1024 {
                throw PDFImportError.tooLarge
            }
            guard let document = CGPDFDocument(copy as CFURL) else { throw PDFImportError.invalid }
            guard document.isUnlocked else { throw PDFImportError.locked }
            guard document.numberOfPages > 0 else { throw PDFImportError.invalid }
            guard document.numberOfPages <= 2000 else { throw PDFImportError.tooLarge }
            let pages = try (0..<document.numberOfPages).map { index -> NotePage in
                guard let page = document.page(at: index + 1) else { throw PDFImportError.invalid }
                let box = page.getBoxRect(.cropBox)
                let rotated = page.rotationAngle % 180 != 0
                let ratio = rotated ? box.width / box.height : box.height / box.width
                guard ratio.isFinite, ratio > 0 else { throw PDFImportError.invalid }
                // Bound the backing layer for unusual posters or long receipts.
                return NotePage(height: PageMetrics.width * min(5, max(0.2, ratio)),
                                pdf: PDFSource(document: id, index: index))
            }
            let name = url.deletingPathExtension().lastPathComponent
            return Notebook(id: id.uuidString, name: String(name.prefix(80)), pages: pages)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }

    static func page(_ source: PDFSource) -> CGPDFPage? {
        let key = source.document as NSUUID
        let document: CGPDFDocument
        if let existing = cache.object(forKey: key) {
            document = existing
        } else {
            guard let file = NotebookStore().pdfURL(for: source.document.uuidString),
                  let pdf = CGPDFDocument(file as CFURL), pdf.isUnlocked else { return nil }
            cache.setObject(pdf, forKey: key)
            document = pdf
        }
        guard source.index >= 0, source.index < document.numberOfPages else { return nil }
        return document.page(at: source.index + 1)
    }

    static func draw(_ page: CGPDFPage, in ctx: CGContext, size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size)
        ctx.saveGState()
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(bounds)
        // getDrawingTransform may shrink a page but won't enlarge it. Apply
        // the fit ourselves, leaving crop origin and rotation to Core Graphics.
        let box = page.getBoxRect(.cropBox)
        let rotated = page.rotationAngle % 180 != 0
        let native = rotated ? CGSize(width: box.height, height: box.width) : box.size
        guard native.width > 0, native.height > 0 else { ctx.restoreGState(); return }
        let fit = min(size.width / native.width, size.height / native.height)
        ctx.translateBy(x: (size.width - native.width * fit) / 2, y: (size.height + native.height * fit) / 2)
        ctx.scaleBy(x: fit, y: -fit)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: native),
                                                  rotate: 0, preserveAspectRatio: true))
        ctx.clip(to: box)
        ctx.drawPDFPage(page)
        ctx.restoreGState()
    }
}

/// Only the page and position outlive a removed image in the conversation.
struct QuestionSource: Equatable {
    let pageID: String
    let label: String
    let center: CGPoint
}

/// Lasso coordinates belong to the document, independent of zoom and sidebar width.
struct QuestionClip: Identifiable {
    let id = UUID()
    let source: QuestionSource
    var label: String { source.label }
    let image: UIImage

    static func outline(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        let distance = hypot(last.x - first.x, last.y - first.y)
        let straight = distance > 12 && points.allSatisfy {
            abs(($0.x - first.x) * (last.y - first.y) - ($0.y - first.y) * (last.x - first.x))
                < distance * max(3, distance * 0.045)
        }
        if straight {
            path.addRect(CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                                width: abs(last.x - first.x), height: abs(last.y - first.y)))
        } else {
            path.addLines(between: points)
            path.closeSubpath()
        }
        return path
    }

    init?(page: NotePage, number: Int, paper: Paper, points: [CGPoint], pageScale: CGFloat) {
        let path = Self.outline(points)
        let size = CGSize(width: page.width, height: page.height)
        let rect = path.boundingBoxOfPath.intersection(CGRect(origin: .zero, size: size))
        guard rect.width > 6, rect.height > 6 else { return nil }
        let pdfPage = page.pdf.flatMap(PDFPaper.page)
        guard page.pdf == nil || pdfPage != nil else { return nil }
        let crop = rect.insetBy(dx: -6, dy: -6)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = min(12, max(3, pageScale), 1760 / max(crop.width, crop.height))
        image = UIGraphicsImageRenderer(size: crop.size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(origin: .zero, size: crop.size))
            ctx.translateBy(x: -crop.minX, y: -crop.minY)
            ctx.clip(to: CGRect(origin: .zero, size: size))
            ctx.addPath(path)
            ctx.clip(using: .evenOdd)
            if let pdfPage {
                PDFPaper.draw(pdfPage, in: ctx, size: size)
            } else {
                paper.draw(in: ctx, size: size, scale: format.scale)
            }
            InkRenderer.drawPage(page, in: ctx)
        }
        let label = page.pdf.map { "PDF 第 \($0.index + 1) 页" } ?? "笔记第 \(number) 页"
        source = QuestionSource(pageID: page.id, label: label, center: CGPoint(x: rect.midX, y: rect.midY))
    }
}
