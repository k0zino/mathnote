import Foundation

/// Order + "last opened notebook" pointer kept in `workspace.json`.
struct WorkspaceIndex: Codable, Equatable {
    var version: Int = 1
    var notebookOrder: [String] = []
    var lastOpenedId: String?
    var savedAt: Double = 0
}

/// Autosave storage under `Application Support/MathNote/`:
///
///     MathNote/
///       workspace.json          index (order + last opened)
///       Notebooks/<uuid>.json   one complete notebook per file
///
/// Each notebook JSON holds metadata (`createdAt` / `updatedAt`) and pages with
/// strokes (`id`, `tool`, `color`, `size`, `points[x,y,pressure,timestamp]`).
final class NotebookStore {
    let rootURL: URL
    let notebooksURL: URL
    let indexURL: URL

    init(baseURL: URL? = nil) {
        let fileManager = FileManager.default
        let root: URL
        if let baseURL {
            root = baseURL
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            root = support.appendingPathComponent("MathNote", isDirectory: true)
        }
        rootURL = root
        notebooksURL = root.appendingPathComponent("Notebooks", isDirectory: true)
        indexURL = root.appendingPathComponent("workspace.json", isDirectory: false)
        ensureDirectories()
    }

    private func ensureDirectories() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: notebooksURL, withIntermediateDirectories: true)
    }

    private func notebookURL(for id: String) -> URL {
        notebooksURL.appendingPathComponent("\(id).json", isDirectory: false)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    // MARK: - Load

    func loadWorkspace() -> (notebooks: [Notebook], index: WorkspaceIndex) {
        ensureDirectories()
        let fileManager = FileManager.default
        var index = WorkspaceIndex()

        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode(WorkspaceIndex.self, from: data) {
            index = decoded
        }

        var loaded: [String: Notebook] = [:]
        if let urls = try? fileManager.contentsOfDirectory(at: notebooksURL, includingPropertiesForKeys: nil) {
            for url in urls where url.pathExtension.lowercased() == "json" {
                guard let data = try? Data(contentsOf: url),
                      let notebook = try? JSONDecoder().decode(Notebook.self, from: data),
                      loaded[notebook.id] == nil else { continue }
                loaded[notebook.id] = notebook
            }
        }

        var ordered: [Notebook] = []
        var seen = Set<String>()
        for id in index.notebookOrder {
            if let notebook = loaded[id], !seen.contains(id) {
                ordered.append(notebook)
                seen.insert(id)
            }
        }
        let remaining = loaded.values
            .filter { !seen.contains($0.id) }
            .sorted { $0.updatedAt > $1.updatedAt }
        ordered.append(contentsOf: remaining)
        // Drop stale ids and append notebook files that were missing from the index.
        index.notebookOrder = ordered.map(\.id)
        return (ordered, index)
    }

    // MARK: - Save

    func saveNotebook(_ notebook: Notebook) throws {
        ensureDirectories()
        let data = try makeEncoder().encode(notebook)
        try data.write(to: notebookURL(for: notebook.id), options: [.atomic])
    }

    func deleteNotebook(id: String) throws {
        let url = notebookURL(for: id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        if let pdf = pdfURL(for: id), FileManager.default.fileExists(atPath: pdf.path) {
            try FileManager.default.removeItem(at: pdf)
        }
    }

    func pdfURL(for id: String) -> URL? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        return notebooksURL.appendingPathComponent(uuid.uuidString).appendingPathExtension("pdf")
    }

    func saveIndex(_ index: WorkspaceIndex) throws {
        ensureDirectories()
        let data = try makeEncoder().encode(index)
        try data.write(to: indexURL, options: [.atomic])
    }
}
