import SwiftUI
import Combine
import UIKit

/// Per-brush ink style: hex color + size multiplier (fed into the shared C++ core).
struct BrushStyle: Codable, Equatable {
    var colorHex: String
    var size: Double
}

/// Quick thickness preset ("细 / 中 / 粗").
struct SizePreset: Identifiable, Equatable {
    let id: String
    let label: String
    let size: Double
}

/// Editor tool selection and per-brush styles. Persisted in `UserDefaults`.
final class ToolSettings: ObservableObject {
    static let penPalette = ["#23262b", "#3b64dc", "#d1483b", "#2f8f5b", "#e8a33d"]
    static let highlighterPalette = ["#f5c542", "#5ecb8a", "#5aa9f5", "#f27ea9", "#b07cf0"]

    static let defaultStyles: [InkBrush: BrushStyle] = [
        .pen: BrushStyle(colorHex: "#23262b", size: 1.0),
        .ballpoint: BrushStyle(colorHex: "#23262b", size: 0.9),
        .fountain: BrushStyle(colorHex: "#1f2a44", size: 1.2),
        .highlighter: BrushStyle(colorHex: "#f5c542", size: 1.0),
    ]

    static let eraserRadiusRange: ClosedRange<Double> = 8...44
    static let presetSizes: [SizePreset] = [
        SizePreset(id: "thin", label: "细", size: 0.6),
        SizePreset(id: "medium", label: "中", size: 1.0),
        SizePreset(id: "bold", label: "粗", size: 1.8),
    ]

    @Published var tool: EditorTool {
        didSet {
            if tool != oldValue {
                previousTool = oldValue
                if tool != .eraser { lastBrush = tool }
                save()
            }
        }
    }
    private var previousTool: EditorTool = .eraser
    private var lastBrush: EditorTool = .pen

    func toggleEraser() {
        tool = tool == .eraser ? lastBrush : .eraser
    }

    func switchPrevious() {
        tool = previousTool
    }

    @Published private(set) var styles: [InkBrush: BrushStyle] {
        didSet { if styles != oldValue { save() } }
    }

    @Published var eraserRadius: Double {
        didSet {
            let clamped = min(max(eraserRadius, Self.eraserRadiusRange.lowerBound), Self.eraserRadiusRange.upperBound)
            if clamped != eraserRadius {
                eraserRadius = clamped
                return
            }
            if eraserRadius != oldValue { save() }
        }
    }

    /// When false, only Apple Pencil touches draw (palm rejection); fingers scroll the page.
    @Published var allowFingerDrawing: Bool {
        didSet { if allowFingerDrawing != oldValue { save() } }
    }

    private static let storageKey = "mathnote.toolSettings.v1"

    private struct Stored: Codable {
        var tool: String
        var styles: [String: BrushStyle]
        var eraserRadius: Double
        var allowFingerDrawing: Bool
        var lastBrush: String?
    }

    init() {
        // On iPad a first swipe should scroll, including in Simulator.
        // Users without a Pencil can enable finger writing in the toolbar.
        let defaultFingerDrawing = UIDevice.current.userInterfaceIdiom == .phone
        var loadedTool: EditorTool = .pen
        var loadedStyles = Self.defaultStyles
        var loadedEraser = 20.0
        var loadedFingerDrawing = defaultFingerDrawing

        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            if let decodedTool = EditorTool(rawValue: stored.tool) {
                loadedTool = decodedTool
            }
            for (key, value) in stored.styles {
                guard let brush = InkBrush(toolKey: key) else { continue }
                let fallback = Self.defaultStyles[brush] ?? BrushStyle(colorHex: "#23262b", size: 1.0)
                let color = InkColor.normalize(value.colorHex) ?? fallback.colorHex
                let range = brush == .highlighter ? 0.5...2.0 : 0.35...2.6
                let size = value.size.isFinite
                    ? min(max(value.size, range.lowerBound), range.upperBound)
                    : fallback.size
                loadedStyles[brush] = BrushStyle(colorHex: color, size: size)
            }
            if stored.eraserRadius.isFinite {
                loadedEraser = min(max(stored.eraserRadius, Self.eraserRadiusRange.lowerBound),
                                   Self.eraserRadiusRange.upperBound)
            }
            loadedFingerDrawing = stored.allowFingerDrawing
            if let name = stored.lastBrush, let last = EditorTool(rawValue: name), last != .eraser {
                lastBrush = last
            }
        }

        self.tool = loadedTool
        self.styles = loadedStyles
        self.eraserRadius = loadedEraser
        self.allowFingerDrawing = loadedFingerDrawing
        if loadedTool == .eraser { previousTool = lastBrush }
        else { lastBrush = loadedTool }
    }

    // MARK: - Current brush helpers

    /// The brush whose style backs the active tool (eraser falls back to pen for display).
    var styleBrush: InkBrush { tool.brush ?? .pen }

    var currentStyle: BrushStyle {
        style(for: styleBrush)
    }

    var currentColorHex: String { currentStyle.colorHex }
    var currentSize: Double { currentStyle.size }
    var activeBrush: InkBrush? { tool.brush }

    func style(for brush: InkBrush) -> BrushStyle {
        styles[brush] ?? Self.defaultStyles[brush] ?? BrushStyle(colorHex: "#23262b", size: 1.0)
    }

    func palette(for brush: InkBrush) -> [String] {
        brush == .highlighter ? Self.highlighterPalette : Self.penPalette
    }

    func sizeRange(for brush: InkBrush) -> ClosedRange<Double> {
        brush == .highlighter ? 0.5...2.0 : 0.35...2.6
    }

    func setColor(_ hex: String) {
        guard let brush = tool.brush, let normalized = InkColor.normalize(hex) else { return }
        let style = style(for: brush)
        guard style.colorHex != normalized else { return }
        var updated = styles
        updated[brush] = BrushStyle(colorHex: normalized, size: style.size)
        styles = updated
    }

    func setSize(_ size: Double, for brush: InkBrush? = nil) {
        let target = brush ?? styleBrush
        let range = sizeRange(for: target)
        let clamped = min(max(size.isFinite ? size : 1.0, range.lowerBound), range.upperBound)
        let style = style(for: target)
        guard abs(style.size - clamped) > 0.0001 else { return }
        var updated = styles
        updated[target] = BrushStyle(colorHex: style.colorHex, size: clamped)
        styles = updated
    }

    // MARK: - Persistence

    private func save() {
        var encodedStyles: [String: BrushStyle] = [:]
        for (brush, style) in styles {
            encodedStyles[brush.toolKey] = style
        }
        let stored = Stored(tool: tool.rawValue,
                            styles: encodedStyles,
                            eraserRadius: eraserRadius,
                            allowFingerDrawing: allowFingerDrawing,
                            lastBrush: lastBrush.rawValue)
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
