import UIKit

/// Settings pushed from SwiftUI into the canvas.
struct InkCanvasConfig: Equatable {
    var tool: EditorTool = .pen
    var colorHex: String = "#23262b"
    var size: Double = 1.0
    var eraserRadius: Double = 20
    var allowFingerDrawing: Bool = false
    var paperGrid = false
    var bottomClearance: CGFloat = 84
    var sidePadding: CGFloat = 24
}

// MARK: - Live (uncommitted) stroke overlay

/// Transparent overlay that redraws only the stroke currently under the stylus. Keeping the
/// live stroke out of `InkPageView` means a moving pen never re-rasterizes committed ink.
final class LiveInkView: UIView {
    var liveStroke: InkStroke?
    var renderScale: CGFloat = 1.0
    /// Called when the layer is about to rasterize, so the owner can reset its dirty-region accumulator.
    var onDraw: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        onDraw?()
        guard let stroke = liveStroke, !stroke.points.isEmpty,
              let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        ctx.scaleBy(x: renderScale, y: renderScale)
        let commands = InkRenderer.rawCommands(tool: stroke.tool, size: stroke.size, points: stroke.points)
        InkRenderer.fill(commands: commands, tool: stroke.tool, colorHex: stroke.color, in: ctx)
        ctx.restoreGState()
    }
}

// MARK: - Drawing surface (page coordinates)

/// The actual handwriting surface. It receives UIKit touches directly, runs the shared C++ ink
/// core on the samples and paints the resulting vector geometry with Core Graphics.
///
/// Coordinate model: the view's frame is the page scaled to the screen (so the backing store is
/// crisp at native screen scale), while all model data stays in 820 x 1160 document units.
/// `renderScale` maps between the two.
final class InkPageView: UIView {
    // Tool configuration (read when a touch begins).
    var tool: EditorTool = .pen
    var colorHex: String = "#23262b"
    var strokeSize: Double = 1.0
    var eraserRadius: Double = 20
    var allowFingerDrawing: Bool = false

    private(set) var renderScale: CGFloat = 1.0
    private(set) var pageSize = CGSize(width: PageMetrics.width, height: PageMetrics.height)
    var paperGrid = false {
        didSet { if oldValue != paperGrid { invalidateFull() } }
    }
    private(set) var strokes: [InkStroke] = []

    var onCommitStrokes: (([InkStroke]) -> Void)?
    /// `(active, lockScroll)`: a stroke started / ended, and whether scrolling must be locked
    /// (true for Apple Pencil strokes so a resting palm cannot drag the page).
    var onDrawingStateChange: ((Bool, Bool) -> Void)?

    private let liveView = LiveInkView()

    private enum ActiveMode { case none, drawing, erasing }
    private weak var activeTouch: UITouch?
    private var activeMode: ActiveMode = .none
    private var liveStroke: InkStroke?
    private var eraseOriginals: [InkStroke]?
    private var eraseDidRemove = false
    /// Document-space union of everything removed during the current erase gesture (for cheap restore).
    private var eraseRemovedBounds: CGRect = .null

    /// When true the next redraw must cover the whole page (partial dirty rects are only safe
    /// after one full rasterization).
    private var needsFullDisplay = true
    /// Unions of document-space damage since the last rasterization. Passing the running union to
    /// `setNeedsDisplay` guarantees every stale pixel is repainted even if several invalidations
    /// happen before Core Animation displays the layer.
    private var pendingPageDirtyDoc: CGRect = .null
    private var pendingLiveDirtyDoc: CGRect = .null

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .white
        contentMode = .redraw
        clipsToBounds = true
        isMultipleTouchEnabled = true
        liveView.frame = bounds
        liveView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        liveView.onDraw = { [weak self] in
            self?.pendingLiveDirtyDoc = .null
        }
        addSubview(liveView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Container API

    /// Replaces the page content (page switch, undo/redo, clear, page add/delete).
    /// Returns true when the page dimensions changed and the container must re-layout.
    @discardableResult
    func load(page: NotePage) -> Bool {
        abortActive()
        let newSize = CGSize(width: max(1, page.width), height: max(1, page.height))
        let sizeChanged = newSize != pageSize
        pageSize = newSize
        strokes = page.strokes
        liveStroke = nil
        liveView.liveStroke = nil
        invalidateFull()
        return sizeChanged
    }

    /// Updates the document -> screen mapping; triggers a crisp vector redraw.
    func apply(renderScale newScale: CGFloat) {
        let clamped = max(0.02, newScale)
        guard abs(clamped - renderScale) > 0.0001 else { return }
        renderScale = clamped
        liveView.renderScale = clamped
        invalidateFull()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if liveView.frame != bounds {
            liveView.frame = bounds
        }
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        if rect.width >= bounds.width - 1 && rect.height >= bounds.height - 1 {
            needsFullDisplay = false
        }
        pendingPageDirtyDoc = .null
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        ctx.scaleBy(x: renderScale, y: renderScale)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: pageSize))
        if paperGrid {
            ctx.setStrokeColor(UIColor(red: 0.88, green: 0.91, blue: 0.95, alpha: 1).cgColor)
            ctx.setLineWidth(0.55)
            for x in stride(from: CGFloat(20), to: pageSize.width, by: 20) {
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: pageSize.height))
            }
            for y in stride(from: CGFloat(20), to: pageSize.height, by: 20) {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: pageSize.width, y: y))
            }
            ctx.strokePath()
        }
        for stroke in strokes {
            InkRenderer.draw(stroke, in: ctx)
        }
        ctx.restoreGState()
    }

    private func invalidateFull() {
        needsFullDisplay = true
        pendingPageDirtyDoc = .null
        pendingLiveDirtyDoc = .null
        setNeedsDisplay()
        liveView.setNeedsDisplay()
    }

    private func viewRect(forDoc rect: CGRect, clippedTo clipBounds: CGRect) -> CGRect {
        rect.applying(CGAffineTransform(scaleX: renderScale, y: renderScale))
            .insetBy(dx: -2, dy: -2)
            .intersection(clipBounds)
    }

    /// Invalidates the screen rect corresponding to a document-space rect.
    private func invalidate(docRect: CGRect) {
        guard !needsFullDisplay else {
            setNeedsDisplay()
            return
        }
        pendingPageDirtyDoc = pendingPageDirtyDoc.isNull ? docRect : pendingPageDirtyDoc.union(docRect)
        let scaled = viewRect(forDoc: pendingPageDirtyDoc, clippedTo: bounds)
        if scaled.isNull || scaled.isEmpty {
            setNeedsDisplay()
        } else {
            setNeedsDisplay(scaled)
        }
    }

    // MARK: Touch input

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let active = activeTouch {
            // Palm rejection: never draw with two touches. One exception: if an accidental finger
            // stroke is in flight (finger drawing enabled) and the Apple Pencil lands, the pen
            // takes over — the finger stroke is discarded and the pencil starts cleanly.
            if active.type != .pencil, let pencil = touches.first(where: { $0.type == .pencil }) {
                restoreErasedStrokesIfNeeded()
                resetActive()
                beginStroke(with: pencil)
            }
            return
        }

        // Prefer an Apple Pencil touch arriving in the same event as a palm/finger.
        let chosen: UITouch?
        if let pencil = touches.first(where: { $0.type == .pencil }) {
            chosen = pencil
        } else if allowFingerDrawing, touches.count == 1, let finger = touches.first {
            chosen = finger
        } else {
            chosen = nil
        }
        if let chosen {
            beginStroke(with: chosen)
        }
    }

    private func beginStroke(with touch: UITouch) {
        activeTouch = touch
        onDrawingStateChange?(true, touch.type == .pencil)

        if tool == .eraser {
            activeMode = .erasing
            eraseOriginals = strokes
            eraseDidRemove = false
            eraseRemovedBounds = .null
            erase(at: documentPoint(from: touch))
        } else {
            activeMode = .drawing
            let brush = tool.brush ?? .pen
            let stroke = InkStroke(tool: brush,
                                   color: colorHex,
                                   size: strokeSize,
                                   points: [makePoint(from: touch, isFirst: true)])
            liveStroke = stroke
            refreshLiveView()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeTouch, let touch = touches.first(where: { $0 === active }) else { return }

        switch activeMode {
        case .drawing:
            guard var stroke = liveStroke else { return }
            let changed = appendSamples(from: touch, event: event, to: &stroke)
            if changed {
                liveStroke = stroke
                refreshLiveView()
            }
        case .erasing:
            let samples = event?.coalescedTouches(for: touch) ?? [touch]
            for sample in samples {
                erase(at: documentPoint(from: sample))
            }
        case .none:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeTouch, let touch = touches.first(where: { $0 === active }) else { return }

        switch activeMode {
        case .drawing:
            if var stroke = liveStroke {
                _ = appendSamples(from: touch, event: event, to: &stroke, ending: true)
                liveStroke = stroke
            }
            finishDrawing()
        case .erasing:
            let samples = event?.coalescedTouches(for: touch) ?? [touch]
            for sample in samples {
                erase(at: documentPoint(from: sample))
            }
            erase(at: documentPoint(from: touch))
            let didRemove = eraseDidRemove
            resetActive()
            if didRemove {
                onCommitStrokes?(strokes)
            }
        case .none:
            resetActive()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeTouch, touches.contains(where: { $0 === active }) else { return }
        // A cancelled eraser gesture restores the strokes it removed (nothing is committed).
        restoreErasedStrokesIfNeeded()
        resetActive()
    }

    /// Puts back everything an in-flight erase gesture removed and repaints only those regions.
    private func restoreErasedStrokesIfNeeded() {
        guard activeMode == .erasing, eraseDidRemove, let originals = eraseOriginals else { return }
        strokes = originals
        if eraseRemovedBounds.isNull {
            invalidateFull()
        } else {
            invalidate(docRect: eraseRemovedBounds)
        }
    }

    // MARK: Stroke lifecycle

    private func finishDrawing() {
        guard let stroke = liveStroke, !stroke.points.isEmpty else {
            resetActive()
            return
        }
        strokes.append(stroke)
        let docBounds = InkRenderer.dirtyBounds(for: stroke)
        resetActive()
        invalidate(docRect: docBounds)
        onCommitStrokes?(strokes)
    }

    private func resetActive() {
        let wasActive = activeMode != .none || activeTouch != nil
        activeTouch = nil
        activeMode = .none
        liveStroke = nil
        eraseOriginals = nil
        eraseDidRemove = false
        eraseRemovedBounds = .null
        clearLiveView()
        if wasActive {
            onDrawingStateChange?(false, false)
        }
    }

    /// Aborts any in-flight touch without committing (used when the page is reloaded).
    private func abortActive() {
        restoreErasedStrokesIfNeeded()
        let wasActive = activeMode != .none || activeTouch != nil
        activeTouch = nil
        activeMode = .none
        liveStroke = nil
        eraseOriginals = nil
        eraseDidRemove = false
        eraseRemovedBounds = .null
        if wasActive {
            onDrawingStateChange?(false, false)
        }
    }

    // MARK: Live overlay

    private func refreshLiveView() {
        let oldBounds = liveView.liveStroke.map { InkRenderer.dirtyBounds(for: $0) }
        liveView.liveStroke = liveStroke
        guard let stroke = liveStroke else {
            if let oldBounds { invalidateLive(docRect: oldBounds) } else { liveView.setNeedsDisplay() }
            return
        }
        var dirty = InkRenderer.dirtyBounds(for: stroke)
        if let oldBounds { dirty = dirty.union(oldBounds) }
        invalidateLive(docRect: dirty)
    }

    private func clearLiveView() {
        let hadStroke = liveView.liveStroke != nil
        let oldBounds = liveView.liveStroke.map { InkRenderer.dirtyBounds(for: $0) }
        liveView.liveStroke = nil
        guard hadStroke else { return }
        if let oldBounds {
            invalidateLive(docRect: oldBounds)
        } else {
            liveView.setNeedsDisplay()
        }
    }

    private func invalidateLive(docRect: CGRect) {
        pendingLiveDirtyDoc = pendingLiveDirtyDoc.isNull ? docRect : pendingLiveDirtyDoc.union(docRect)
        let scaled = viewRect(forDoc: pendingLiveDirtyDoc, clippedTo: liveView.bounds)
        if scaled.isNull || scaled.isEmpty {
            liveView.setNeedsDisplay()
        } else {
            liveView.setNeedsDisplay(scaled)
        }
    }

    // MARK: Sampling & pressure

    private func documentPoint(from touch: UITouch) -> CGPoint {
        let point = touch.preciseLocation(in: self)
        let scale = max(renderScale, 0.001)
        return CGPoint(x: point.x / scale, y: point.y / scale)
    }

    private func makePoint(from touch: UITouch, isFirst: Bool) -> InkPoint {
        let location = documentPoint(from: touch)
        return InkPoint(x: Double(location.x),
                        y: Double(location.y),
                        pressure: normalizedPressure(for: touch, isFirst: isFirst),
                        timestamp: touch.timestamp)
    }

    /// Apple Pencil: force / maximumPossibleForce clamped to [0.05, 1]; the first sample uses
    /// at least 0.25 like the desktop/Android input pipelines. Finger / mouse: 0.5.
    private func normalizedPressure(for touch: UITouch, isFirst: Bool) -> Double {
        guard touch.type == .pencil else { return 0.5 }
        let maximum = Double(touch.maximumPossibleForce)
        var raw = maximum > 0 ? Double(touch.force) / maximum : 0
        if !raw.isFinite { raw = 0 }
        var pressure = min(max(raw, 0.05), 1.0)
        if isFirst && pressure < 0.25 { pressure = 0.25 }
        return pressure
    }

    /// Consumes every coalesced touch pair (Apple Pencil reports up to 240 Hz) so fast strokes
    /// keep all samples. Returns true when at least one point was appended.
    ///
    /// When `ending` is true the finger/stylus is lifting: the ended touch's `force` collapses
    /// toward zero while lifting, which would make every stroke taper into a thin hook. So
    /// lift-off samples are not consumed and the final location is appended while holding the
    /// previous sample's pressure.
    @discardableResult
    private func appendSamples(from touch: UITouch,
                               event: UIEvent?,
                               to stroke: inout InkStroke,
                               ending: Bool = false) -> Bool {
        var changed = false
        if !ending, let coalesced = event?.coalescedTouches(for: touch) {
            for sample in coalesced {
                if appendSample(sample, to: &stroke, holdingPressure: false) {
                    changed = true
                }
            }
        }
        // Always consider the current touch as well (the distance filter drops duplicates if
        // the coalesced list already ended with it).
        if appendSample(touch, to: &stroke, holdingPressure: ending) {
            changed = true
        }
        return changed
    }

    @discardableResult
    private func appendSample(_ touch: UITouch, to stroke: inout InkStroke, holdingPressure: Bool) -> Bool {
        let location = documentPoint(from: touch)
        if let last = stroke.points.last {
            let dx = Double(location.x) - last.x
            let dy = Double(location.y) - last.y
            // Drop duplicate samples (coalesced arrays repeat the current touch); 0.2 doc units.
            if dx * dx + dy * dy < 0.04 { return false }
        }
        let pressure: Double
        if holdingPressure, let previousPressure = stroke.points.last?.pressure {
            pressure = previousPressure
        } else {
            pressure = normalizedPressure(for: touch, isFirst: stroke.points.isEmpty)
        }
        stroke.points.append(InkPoint(x: Double(location.x),
                                      y: Double(location.y),
                                      pressure: pressure,
                                      timestamp: touch.timestamp))
        return true
    }

    // MARK: Eraser (whole-stroke)

    private func erase(at point: CGPoint) {
        guard activeMode == .erasing, !strokes.isEmpty else { return }
        let radius = CGFloat(eraserRadius)
        var remaining: [InkStroke] = []
        remaining.reserveCapacity(strokes.count)
        var removedBounds: CGRect = .null
        var removedAny = false
        for stroke in strokes {
            if InkRenderer.hitTest(stroke: stroke, at: point, radius: radius) {
                removedAny = true
                let bounds = InkRenderer.dirtyBounds(for: stroke)
                removedBounds = removedBounds.isNull ? bounds : removedBounds.union(bounds)
            } else {
                remaining.append(stroke)
            }
        }
        guard removedAny else { return }
        strokes = remaining
        eraseDidRemove = true
        eraseRemovedBounds = eraseRemovedBounds.isNull ? removedBounds : eraseRemovedBounds.union(removedBounds)
        invalidate(docRect: removedBounds)
    }
}

// MARK: - Scrollable page container

/// Fit-to-width page inside a vertical scroll view.
///
/// * Apple Pencil touches never scroll; fingers scroll (one finger when only Apple Pencil
///   writes, two fingers while finger drawing is enabled so one finger can draw).
/// * Scrolling is locked while a stroke is in flight, so a resting palm cannot move the page.
final class InkCanvasView: UIScrollView {
    var onCommitStrokes: (([InkStroke]) -> Void)?
    var onDrawingActiveChange: ((Bool) -> Void)?

    private(set) var pageView = InkPageView()
    private let paperView = UIView()

    private var config = InkCanvasConfig()
    private var hasConfig = false
    private var loadedPageKey: String?
    private var loadedToken: Int?
    private var pendingScrollToTop = true
    private var lastScale: CGFloat = 0
    private var lastLayoutKey = LayoutKey(viewport: .zero, scaled: .zero, side: 0, clearance: 0)

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        showsVerticalScrollIndicator = true
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = false
        bounces = true
        bouncesZoom = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        canCancelContentTouches = true
        isDirectionalLockEnabled = true
        // Finger only: Apple Pencil must never pan the page while writing.
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]

        paperView.isUserInteractionEnabled = false
        paperView.backgroundColor = .white
        paperView.layer.shadowColor = UIColor.black.cgColor
        paperView.layer.shadowOpacity = 0.11
        paperView.layer.shadowRadius = 9
        paperView.layer.shadowOffset = CGSize(width: 0, height: 3)

        addSubview(paperView)
        addSubview(pageView)

        pageView.onCommitStrokes = { [weak self] strokes in
            self?.onCommitStrokes?(strokes)
        }
        pageView.onDrawingStateChange = { [weak self] active, lockScroll in
            guard let self else { return }
            // Stop any momentum scroll when a stroke starts. Apple Pencil strokes also lock
            // panning for their duration so a resting palm cannot drag the page under the pen.
            // Finger strokes (when finger drawing is enabled) keep pan alive (2-finger minimum),
            // so a two-finger drag cancels the finger stroke and scrolls as users expect.
            if active && self.isDecelerating {
                self.setContentOffset(self.contentOffset, animated: false)
            }
            let shouldEnablePan = !(active && lockScroll)
            if self.panGestureRecognizer.isEnabled != shouldEnablePan {
                self.panGestureRecognizer.isEnabled = shouldEnablePan
            }
            self.onDrawingActiveChange?(active)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        true
    }

    // MARK: Configuration

    func apply(config newConfig: InkCanvasConfig) {
        guard !hasConfig || newConfig != config else { return }
        let previous = config
        let wasConfigured = hasConfig
        config = newConfig
        hasConfig = true

        pageView.tool = newConfig.tool
        pageView.colorHex = newConfig.colorHex
        pageView.strokeSize = newConfig.size
        pageView.eraserRadius = newConfig.eraserRadius
        pageView.allowFingerDrawing = newConfig.allowFingerDrawing
        pageView.paperGrid = newConfig.paperGrid

        if !wasConfigured || previous.allowFingerDrawing != newConfig.allowFingerDrawing {
            panGestureRecognizer.minimumNumberOfTouches = newConfig.allowFingerDrawing ? 2 : 1
        }
        if !wasConfigured || previous.bottomClearance != newConfig.bottomClearance || previous.sidePadding != newConfig.sidePadding {
            setNeedsLayout()
        }
    }

    /// Loads `page` into the canvas when the page key or the canvas revision changed.
    /// `pageKey` identifies notebook + page; `token` is the controller's `canvasRevision`.
    func sync(page: NotePage, pageKey: String, token: Int) {
        let firstLoad = loadedToken == nil
        let pageChanged = loadedPageKey != pageKey
        guard firstLoad || pageChanged || loadedToken != token else { return }

        let sizeChanged = pageView.load(page: page)
        loadedPageKey = pageKey
        loadedToken = token
        if pageChanged || firstLoad {
            pendingScrollToTop = true
        }
        if sizeChanged || pageChanged || firstLoad {
            setNeedsLayout()
        }
    }

    // MARK: Layout

    private struct LayoutKey: Equatable {
        var viewport: CGSize
        var scaled: CGSize
        var side: CGFloat
        var clearance: CGFloat
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let viewport = bounds.size
        guard viewport.width > 8, viewport.height > 8 else { return }

        let pageSize = pageView.pageSize
        let side = max(0, config.sidePadding)
        let clearance = max(0, config.bottomClearance)
        let scale = max(0.05, (viewport.width - side * 2) / pageSize.width)
        let scaled = CGSize(width: pageSize.width * scale, height: pageSize.height * scale)

        if abs(scale - lastScale) > 0.0005 {
            lastScale = scale
            pageView.apply(renderScale: scale)
        }
        if pageView.frame.size != scaled {
            pageView.frame = CGRect(origin: .zero, size: scaled)
            paperView.frame = pageView.frame
            paperView.layer.shadowPath = UIBezierPath(rect: paperView.bounds).cgPath
        }
        if contentSize != scaled {
            contentSize = scaled
        }

        // UIScrollView calls layoutSubviews on every scrolling frame (bounds.origin changes).
        // Inset/offset math must only run when geometry actually changed, otherwise clamping
        // contentOffset would fight rubber-band bounces and scrolling would feel stiff.
        let key = LayoutKey(viewport: viewport, scaled: scaled, side: side, clearance: clearance)
        guard pendingScrollToTop || key != lastLayoutKey else { return }
        let geometryChanged = key != lastLayoutKey
        lastLayoutKey = key

        let insetX = max(0, (viewport.width - scaled.width) / 2)
        let topPad: CGFloat = 14
        let bottomPad: CGFloat = 14 + clearance
        let fitsCompletely = scaled.height + topPad + bottomPad < viewport.height
        let topInset: CGFloat = fitsCompletely
            ? topPad + (viewport.height - scaled.height - topPad - bottomPad) / 2
            : topPad
        let insets = UIEdgeInsets(top: topInset, left: insetX, bottom: bottomPad, right: insetX)
        if contentInset != insets {
            contentInset = insets
        }

        let minY = -topInset
        let maxY = max(minY, scaled.height + bottomPad - viewport.height)
        let targetY: CGFloat
        if pendingScrollToTop {
            pendingScrollToTop = false
            targetY = minY
        } else if geometryChanged {
            // Keep the reading position across rotation / clearance changes, clamped to range.
            targetY = min(max(contentOffset.y, minY), maxY)
        } else {
            return
        }
        let targetX = -insetX
        if abs(contentOffset.x - targetX) > 0.5 || abs(contentOffset.y - targetY) > 0.5 {
            contentOffset = CGPoint(x: targetX, y: targetY)
        }
    }
}
