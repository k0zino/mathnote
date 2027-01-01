import Foundation

/// Document page size shared with the desktop / Android editions (portrait A4-like).
enum PageMetrics {
    static let width: Double = 820
    static let height: Double = 1160
}

enum Paper: String, Codable, CaseIterable, Identifiable {
    case plain, grid, creamGrid
    var id: String { rawValue }

    var label: String {
        switch self {
        case .plain: return "白纸"
        case .grid: return "白色方格"
        case .creamGrid: return "淡黄方格"
        }
    }
}

/// Brushes supported by the shared C++ core. Raw values MUST match `mathnote::ink::Brush`.
enum InkBrush: Int, Codable, CaseIterable, Identifiable, Hashable {
    case pen = 0
    case ballpoint = 1
    case fountain = 2
    case highlighter = 3

    var id: Int { rawValue }

    /// Stable string key used in the notebook JSON (`"tool"`).
    var toolKey: String {
        switch self {
        case .pen: return "pen"
        case .ballpoint: return "ballpoint"
        case .fountain: return "fountain"
        case .highlighter: return "highlighter"
        }
    }

    init?(toolKey: String) {
        switch toolKey.lowercased() {
        case "pen": self = .pen
        case "ballpoint": self = .ballpoint
        case "fountain": self = .fountain
        case "highlighter": self = .highlighter
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .pen: return "压感笔"
        case .ballpoint: return "圆珠笔"
        case .fountain: return "钢笔"
        case .highlighter: return "荧光笔"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .ballpoint: return "pencil"
        case .fountain: return "paintbrush.pointed"
        case .highlighter: return "highlighter"
        }
    }
}

/// A tool in the editor palette: the four ink brushes plus the stroke eraser.
enum EditorTool: String, CaseIterable, Identifiable {
    case pen
    case ballpoint
    case fountain
    case highlighter
    case eraser

    var id: String { rawValue }

    var brush: InkBrush? {
        switch self {
        case .pen: return .pen
        case .ballpoint: return .ballpoint
        case .fountain: return .fountain
        case .highlighter: return .highlighter
        case .eraser: return nil
        }
    }

    init(brush: InkBrush) {
        switch brush {
        case .pen: self = .pen
        case .ballpoint: self = .ballpoint
        case .fountain: self = .fountain
        case .highlighter: self = .highlighter
        }
    }

    var label: String {
        switch self {
        case .pen: return "压感笔"
        case .ballpoint: return "圆珠笔"
        case .fountain: return "钢笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        }
    }

    var symbol: String {
        switch self {
        case .eraser: return "eraser"
        default: return brush?.symbol ?? "pencil.tip"
        }
    }
}

/// Decodes `T` if possible and yields `nil` otherwise, so one corrupt stroke or page never
/// invalidates the whole notebook file.
private struct FailableDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try? container.decode(T.self)
    }
}

/// One sampled input point in document coordinates (820 x 1160 page space).
struct InkPoint: Codable, Equatable {
    var x: Double
    var y: Double
    var pressure: Double
    var timestamp: Double
}

/// One committed stroke. JSON keys: id / tool / color / size / points.
struct InkStroke: Codable, Identifiable, Equatable {
    var id: String
    var tool: InkBrush
    var color: String
    var size: Double
    var points: [InkPoint]

    init(id: String = UUID().uuidString,
         tool: InkBrush,
         color: String,
         size: Double,
         points: [InkPoint]) {
        self.id = id
        self.tool = tool
        self.color = color
        self.size = size
        self.points = points
    }
}

extension InkStroke {
    enum CodingKeys: String, CodingKey {
        case id
        case tool
        case color
        case size
        case points
        /// Legacy / Android field name, accepted when decoding.
        case brush
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        id = decodedID.isEmpty ? UUID().uuidString : decodedID

        if let key = try? container.decode(String.self, forKey: .tool), let brush = InkBrush(toolKey: key) {
            tool = brush
        } else if let raw = try? container.decode(Int.self, forKey: .tool), let brush = InkBrush(rawValue: raw) {
            tool = brush
        } else if let raw = try? container.decode(Int.self, forKey: .brush), let brush = InkBrush(rawValue: raw) {
            tool = brush
        } else {
            throw DecodingError.dataCorruptedError(forKey: .tool, in: container, debugDescription: "Unknown stroke tool")
        }

        let decodedColor = try container.decodeIfPresent(String.self, forKey: .color) ?? "#23262b"
        color = InkColor.normalize(decodedColor) ?? "#23262b"

        let decodedSize = try container.decodeIfPresent(Double.self, forKey: .size) ?? 1.0
        size = (decodedSize.isFinite && decodedSize > 0) ? min(decodedSize, 20) : 1.0

        let decodedPoints = try container.decodeIfPresent([InkPoint].self, forKey: .points) ?? []
        points = decodedPoints.compactMap { point in
            guard point.x.isFinite, point.y.isFinite else { return nil }
            let pressure = point.pressure.isFinite ? min(max(point.pressure, 0.05), 1.0) : 0.5
            let timestamp = point.timestamp.isFinite ? point.timestamp : 0
            return InkPoint(x: point.x, y: point.y, pressure: pressure, timestamp: timestamp)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(tool.toolKey, forKey: .tool)
        try container.encode(color, forKey: .color)
        try container.encode(size, forKey: .size)
        try container.encode(points, forKey: .points)
    }
}

/// Immutable reference into the local PDF. Page numbers in the source never
/// change when the user adds, deletes or undoes notebook pages.
struct PDFSource: Codable, Equatable {
    let document: UUID
    let index: Int
}

/// One page of the notebook with its own stroke list.
struct NotePage: Codable, Identifiable, Equatable {
    var id: String
    var width: Double
    var height: Double
    var strokes: [InkStroke]
    var pdf: PDFSource?

    init(id: String = UUID().uuidString,
         width: Double = PageMetrics.width,
         height: Double = PageMetrics.height,
         strokes: [InkStroke] = [],
         pdf: PDFSource? = nil) {
        self.id = id
        self.width = width
        self.height = height
        self.strokes = strokes
        self.pdf = pdf
    }

    static func blank() -> NotePage {
        NotePage()
    }
}

extension NotePage {
    enum CodingKeys: String, CodingKey {
        case id
        case width
        case height
        case strokes
        case pdf
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        id = decodedID.isEmpty ? UUID().uuidString : decodedID

        let decodedWidth = try container.decodeIfPresent(Double.self, forKey: .width) ?? PageMetrics.width
        let decodedHeight = try container.decodeIfPresent(Double.self, forKey: .height) ?? PageMetrics.height
        width = (decodedWidth.isFinite && decodedWidth > 0) ? decodedWidth : PageMetrics.width
        height = (decodedHeight.isFinite && decodedHeight > 0) ? decodedHeight : PageMetrics.height
        pdf = try? container.decode(PDFSource.self, forKey: .pdf)

        let decodedStrokes = try container.decodeIfPresent([FailableDecodable<InkStroke>].self, forKey: .strokes) ?? []
        // Drop empty strokes; keep valid ones. Duplicate ids (e.g. hand-merged JSON) get fresh
        // ids so SwiftUI list identities, erase hit tracking and render caches stay unambiguous.
        var seenIDs = Set<String>()
        strokes = decodedStrokes.compactMap(\.value).compactMap { stroke in
            guard !stroke.points.isEmpty else { return nil }
            var fixed = stroke
            if !seenIDs.insert(fixed.id).inserted {
                fixed.id = UUID().uuidString
            }
            return fixed
        }
    }
}

/// A notebook: ordered pages plus metadata. Persisted as one JSON file per notebook.
struct Notebook: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var currentPageId: String
    var createdAt: Double
    var updatedAt: Double
    var pages: [NotePage]
    var paper: Paper = .plain

    init(id: String = UUID().uuidString,
         name: String,
         currentPageId: String? = nil,
         createdAt: Double = Date.now.timeIntervalSince1970,
         updatedAt: Double = Date.now.timeIntervalSince1970,
         pages: [NotePage] = [NotePage.blank()]) {
        let safePages = pages.isEmpty ? [NotePage.blank()] : pages
        self.id = id
        self.name = name
        self.pages = safePages
        if let currentPageId, safePages.contains(where: { $0.id == currentPageId }) {
            self.currentPageId = currentPageId
        } else {
            self.currentPageId = safePages[0].id
        }
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    static func newBlank(name: String) -> Notebook {
        Notebook(name: name)
    }

    var currentPageIndex: Int {
        pages.firstIndex(where: { $0.id == currentPageId }) ?? 0
    }

    var currentPage: NotePage {
        guard !pages.isEmpty else { return NotePage.blank() }
        return pages[min(max(currentPageIndex, 0), pages.count - 1)]
    }

    var totalStrokeCount: Int {
        pages.reduce(0) { $0 + $1.strokes.count }
    }

    var previewPage: NotePage {
        guard var best = pages.first else { return NotePage.blank() }
        for page in pages where page.strokes.count > best.strokes.count {
            best = page
        }
        return best
    }
}

extension Notebook {
    enum CodingKeys: String, CodingKey {
        case id
        case name
        case currentPageId
        case createdAt
        case updatedAt
        case pages
        case paper
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        id = decodedID.isEmpty ? UUID().uuidString : decodedID

        let decodedName = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        name = decodedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名笔记" : decodedName

        let now = Date.now.timeIntervalSince1970
        let decodedCreated = try container.decodeIfPresent(Double.self, forKey: .createdAt) ?? now
        let decodedUpdated = try container.decodeIfPresent(Double.self, forKey: .updatedAt) ?? decodedCreated
        createdAt = decodedCreated.isFinite ? decodedCreated : now
        updatedAt = decodedUpdated.isFinite ? decodedUpdated : createdAt
        // Older notebooks used one app-wide preference. Never discard a notebook
        // because its paper was added by a newer version.
        paper = (try? container.decode(Paper.self, forKey: .paper))
            ?? (UserDefaults.standard.bool(forKey: "mathnote.grid") ? .grid : .plain)

        var decodedPages = (try container.decodeIfPresent([FailableDecodable<NotePage>].self, forKey: .pages) ?? [])
            .compactMap(\.value)
        if decodedPages.isEmpty {
            decodedPages = [NotePage.blank()]
        }
        // Keep the first page with a given id (currentPageId may reference it); re-id later duplicates.
        var seenPageIDs = Set<String>()
        pages = decodedPages.map { page in
            guard !seenPageIDs.insert(page.id).inserted else { return page }
            var fixed = page
            fixed.id = UUID().uuidString
            seenPageIDs.insert(fixed.id)
            return fixed
        }

        let decodedCurrent = try container.decodeIfPresent(String.self, forKey: .currentPageId) ?? ""
        currentPageId = pages.contains(where: { $0.id == decodedCurrent }) ? decodedCurrent : pages[0].id
    }
}

/// Lightweight value shown on library cards (keeps the SwiftUI list cheap to diff).
struct NotebookSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let pageCount: Int
    let strokeCount: Int
    let createdAt: Double
    let updatedAt: Double
    let previewPage: NotePage
    let paper: Paper
    let isLastOpened: Bool
}
