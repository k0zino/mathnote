import UIKit

/// Settings pushed from SwiftUI into the canvas.
struct InkCanvasConfig: Equatable {
    var tool: EditorTool = .pen
    var colorHex: String = "#23262b"
    var size: Double = 1.0
    var eraserRadius: Double = 20
    var allowFingerDrawing: Bool = false
    var selecting = false
    var acceptsFingerInput: Bool { allowFingerDrawing || selecting }
    var paper: Paper = .plain
    var fitWidth = true
    var fitRequest = 0
    var zoomSteps = 0
    var revealSource: QuestionSource?
    var revealRequest = 0
    var sidePadding: CGFloat = 14
}

extension Paper {
    func draw(in context: CGContext, size: CGSize, scale: CGFloat, preview: Bool = false) {
        let yellow = self == .creamGrid
        let sheet = yellow ? UIColor(hex: "#fff6d7") ?? .white : .white
        context.setFillColor(sheet.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        guard self != .plain else { return }
        let line = UIColor(hex: yellow ? "#dfcfa5" : "#cedcec") ?? .lightGray
        context.setStrokeColor(line.cgColor)
        context.setLineWidth(max(0.4, 0.5 / scale))
        let step: CGFloat = preview ? 80 : 20
        for x in stride(from: step, to: size.width, by: step) {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size.height))
        }
        for y in stride(from: step, to: size.height, by: step) {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.strokePath()
    }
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

/// One screen-sized high-resolution pass, composited below the live pen. Its
/// bounds use the same coordinate space as the page, including the origin.
private final class PageDetailView: UIView {
    weak var page: InkPageView?

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        page?.paintPage(in: context)
    }
}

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
    var acceptsFingerInput = false
    var selecting = false {
        didSet { if oldValue != selecting { abortActive() } }
    }
    var onSelection: (([CGPoint], CGFloat) -> Void)?
    var canBegin: ((UITouch) -> Bool)?

    private(set) var renderScale: CGFloat = 1.0
    private(set) var pageSize = CGSize(width: PageMetrics.width, height: PageMetrics.height)
    var paper: Paper = .plain {
        didSet { if oldValue != paper { invalidateFull() } }
    }
    private(set) var strokes: [InkStroke] = []
    private var pdfPage: CGPDFPage?
    private var missingPDF = false

    var onCommitStrokes: (([InkStroke]) -> Void)?
    /// `(active, lockScroll)`: a stroke started / ended, and whether scrolling must be locked
    /// (true for Apple Pencil strokes so a resting palm cannot drag the page).
    var onDrawingStateChange: ((Bool, Bool) -> Void)?

    private let liveView = LiveInkView()
    private var detailView: PageDetailView?
    private let lasso = CAShapeLayer()
    private var selection: [CGPoint] = []

    private enum ActiveMode { case none, drawing, erasing, selecting }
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
        lasso.fillRule = .evenOdd
        lasso.strokeColor = UIColor.systemBlue.cgColor
        lasso.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        lasso.lineDashPattern = [6, 4]
        lasso.lineWidth = 1.5
        lasso.lineJoin = .round
        lasso.actions = ["path": NSNull()]
        layer.addSublayer(lasso)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Container API

    /// Reused views must discard pending input and old magnified regions.
    func load(page: NotePage) {
        abortActive()
        detailView?.removeFromSuperview()
        detailView = nil
        pageSize = CGSize(width: max(1, page.width), height: max(1, page.height))
        pdfPage = page.pdf.flatMap(PDFPaper.page)
        missingPDF = page.pdf != nil && pdfPage == nil
        strokes = page.strokes
        liveStroke = nil
        liveView.liveStroke = nil
        invalidateFull()
    }

    /// Updates the document -> screen mapping; triggers a crisp vector redraw.
    func apply(renderScale newScale: CGFloat) {
        let clamped = max(0.02, newScale)
        guard abs(clamped - renderScale) > 0.0001 else { return }
        renderScale = clamped
        liveView.renderScale = clamped
        invalidateFull()
    }

    /// Keep the full-page backing stores bounded during a moving pinch. A
    /// separate visible rectangle supplies the detail at high magnification.
    func finishZoom(_ zoom: CGFloat) {
        let screenScale = traitCollection.displayScale
        let limit = 3072 / max(1, bounds.width, bounds.height)
        let scale = min(limit, screenScale * max(0.35, zoom))
        guard abs(contentScaleFactor - scale) > 0.01 else { return }
        contentScaleFactor = scale
        liveView.contentScaleFactor = scale
        invalidateFull()
    }

    func refine(visible: CGRect, zoom: CGFloat) {
        let region = visible.insetBy(dx: -4, dy: -4).integral.intersection(bounds)
        let scale = min(traitCollection.displayScale * zoom,
                        4096 / max(1, region.width, region.height),
                        sqrt(5_000_000 / max(1, region.width * region.height)))
        guard !region.isEmpty, scale > contentScaleFactor * 1.06 else {
            detailView?.removeFromSuperview()
            detailView = nil
            return
        }
        let detail = detailView ?? PageDetailView()
        if detailView == nil {
            detail.page = self
            detail.isOpaque = true
            detail.backgroundColor = .white
            detail.isUserInteractionEnabled = false
            insertSubview(detail, belowSubview: liveView)
            detailView = detail
        }
        guard detail.bounds != region || abs(detail.contentScaleFactor - scale) > 0.01 else { return }
        detail.bounds = region
        detail.center = CGPoint(x: region.midX, y: region.midY)
        detail.contentScaleFactor = scale
        detail.setNeedsDisplay()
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
        paintPage(in: ctx)
    }

    fileprivate func paintPage(in ctx: CGContext) {
        ctx.saveGState()
        ctx.scaleBy(x: renderScale, y: renderScale)
        if let pdfPage {
            PDFPaper.draw(pdfPage, in: ctx, size: pageSize)
        } else if missingPDF {
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: pageSize))
            ("PDF 原件不可用 · 仅显示批注" as NSString).draw(at: CGPoint(x: 16, y: 16),
                withAttributes: [.foregroundColor: UIColor.darkGray, .font: UIFont.systemFont(ofSize: 16)])
        } else {
            paper.draw(in: ctx, size: pageSize, scale: renderScale)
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
        detailView?.setNeedsDisplay()
        liveView.setNeedsDisplay()
    }

    private func viewRect(forDoc rect: CGRect, clippedTo clipBounds: CGRect) -> CGRect {
        rect.applying(CGAffineTransform(scaleX: renderScale, y: renderScale))
            .insetBy(dx: -2, dy: -2)
            .intersection(clipBounds)
    }

    /// Invalidates the screen rect corresponding to a document-space rect.
    private func invalidate(docRect: CGRect) {
        if let detail = detailView {
            let dirty = viewRect(forDoc: docRect, clippedTo: detail.bounds)
            if !dirty.isEmpty { detail.setNeedsDisplay(dirty) }
        }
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
            } else if active.type != .pencil && touches.contains(where: { $0.type == .direct }) {
                cancelFingerInput()
            }
            return
        }

        // Prefer an Apple Pencil touch arriving in the same event as a palm/finger.
        let chosen: UITouch?
        if let pencil = touches.first(where: { $0.type == .pencil }) {
            chosen = pencil
        } else if acceptsFingerInput, touches.count == 1, let finger = touches.first {
            chosen = finger
        } else {
            chosen = nil
        }
        if let chosen {
            beginStroke(with: chosen)
        }
    }

    private func beginStroke(with touch: UITouch) {
        guard canBegin?(touch) ?? true else { return }
        activeTouch = touch
        onDrawingStateChange?(true, touch.type == .pencil)

        if selecting {
            activeMode = .selecting
            selection = [documentPoint(from: touch)]
        } else if tool == .eraser {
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
        case .selecting:
            for sample in event?.coalescedTouches(for: touch) ?? [touch] {
                let point = documentPoint(from: sample)
                if let last = selection.last, hypot(point.x - last.x, point.y - last.y) < 0.7 { continue }
                selection.append(point)
            }
            var transform = CGAffineTransform(scaleX: renderScale, y: renderScale)
            lasso.path = QuestionClip.outline(selection).copy(using: &transform)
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
        case .selecting:
            selection.append(documentPoint(from: touch))
            let points = selection
            resetActive()
            let projected = convert(CGRect(x: 0, y: 0, width: renderScale, height: 1), to: nil)
            onSelection?(points, projected.width * traitCollection.displayScale)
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

    func cancelFingerInput() {
        guard let touch = activeTouch, touch.type != .pencil else { return }
        restoreErasedStrokesIfNeeded()
        resetActive()
    }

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
        selection = []
        lasso.path = nil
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
    fileprivate func abortActive() {
        restoreErasedStrokesIfNeeded()
        resetActive()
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
        return CGPoint(x: min(pageSize.width, max(0, point.x / scale)),
                       y: min(pageSize.height, max(0, point.y / scale)))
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

/// Keep the shadow outside the clipped PDF, handwriting and lasso layers.
private final class PaperSheet: UIView {
    let ink = InkPageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.11
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
        ink.frame = bounds
        ink.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(ink)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
    }
}

/// A single UIScrollView supplies momentum, simultaneous pinch/pan and
/// rubber-banding for the whole notebook. Only nearby sheets have views.
final class InkCanvasView: UIScrollView, UIScrollViewDelegate, UIPencilInteractionDelegate {
    static let maxZoom: CGFloat = 8
    var onCommitStrokes: ((String, [InkStroke]) -> Void)?
    var onSelection: ((NotePage, Int, [CGPoint], CGFloat) -> Void)?
    var onZoom: ((Int) -> Void)?
    var onDrawingActiveChange: ((Bool) -> Void)?
    var onRead: ((String, Bool) -> Void)?
    var onAppend: (() -> Void)?
    var onPencilAction: ((UIPencilPreferredAction) -> Void)?

    private let paperView = UIView()
    private var pages: [NotePage] = []
    private var layout = PaperStack()
    private var sheets: [Int: PaperSheet] = [:]
    private var recycled: [PaperSheet] = []
    private weak var drawingView: InkPageView?
    private var current = 0
    private var fitReference = 0

    private var config = InkCanvasConfig()
    private var hasConfig = false
    private var loadedToken: Int?
    private var loadedJump = 0
    private var pendingJump = true
    private var lastViewport = CGSize.zero
    // UIScrollView can clamp contentOffset to the *old* page during a width
    // change. Keep the last user position before a sidebar or rotation relayout.
    private var readingOffset = CGPoint.zero
    private var resetting = false
    private var resetZoom = true
    private var needsReflow = true
    private var lastRevealRequest = 0
    private var pendingReveal: (index: Int, point: CGPoint)?
    private var lastReportedZoom = 0
    private var fitWholePage = false
    private var lockedX: CGFloat?
    private var pinchInDrag = false
    private var pinchAnchorY: CGFloat?
    private var appendOnRelease = false
    private var armed = false
    private let hint = UILabel()
    private let feedback = UISelectionFeedbackGenerator()
    private let gap: CGFloat = 12

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = true
        bounces = true
        bouncesZoom = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        canCancelContentTouches = true
        minimumZoomScale = 0.35
        maximumZoomScale = Self.maxZoom
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGestureRecognizer?.allowedTouchTypes = panGestureRecognizer.allowedTouchTypes
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)

        paperView.backgroundColor = .clear
        addSubview(paperView)
        hint.textColor = .label
        hint.textAlignment = .center
        hint.font = UIFont(name: "AdwaitaSans", size: 16).map { UIFontMetrics(forTextStyle: .callout).scaledFont(for: $0) }
            ?? .preferredFont(forTextStyle: .callout)
        hint.adjustsFontForContentSizeCategory = true
        hint.backgroundColor = .secondarySystemBackground
        hint.layer.masksToBounds = true
        hint.isHidden = true
        addSubview(hint)
    }

    private func configure(_ view: InkPageView) {
        view.tool = config.tool
        view.colorHex = config.colorHex
        view.strokeSize = config.size
        view.eraserRadius = config.eraserRadius
        view.acceptsFingerInput = config.acceptsFingerInput
        view.selecting = config.selecting
        view.paper = config.paper
    }

    private func makeSheet(_ index: Int) -> PaperSheet {
        let sheet = recycled.popLast() ?? PaperSheet()
        let view = sheet.ink
        let id = pages[index].id
        view.load(page: pages[index])
        configure(view)
        view.canBegin = { [weak self] touch in
            guard let self, !self.isZooming else { return false }
            if let other = self.drawingView {
                other.cancelFingerInput()
                // A second finger on a different sheet also cancels drawing.
                return touch.type == .pencil && self.drawingView == nil
            }
            return touch.type == .pencil || !self.isDragging
        }
        view.onCommitStrokes = { [weak self] strokes in
            guard let self, self.pages.indices.contains(index), self.pages[index].id == id else { return }
            self.current = index
            self.onCommitStrokes?(id, strokes)
        }
        view.onSelection = { [weak self] points, scale in
            guard let self, self.pages.indices.contains(index), self.pages[index].id == id else { return }
            self.current = index
            self.onSelection?(self.pages[index], index, points, scale)
        }
        view.onDrawingStateChange = { [weak self, weak view] active, lockScroll in
            guard let self else { return }
            self.drawingView = active ? view : nil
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
            self.pinchGestureRecognizer?.isEnabled = shouldEnablePan
            self.onDrawingActiveChange?(active)
        }
        paperView.addSubview(sheet)
        return sheet
    }

    private func recycle(_ index: Int) {
        guard let sheet = sheets.removeValue(forKey: index) else { return }
        sheet.ink.abortActive()
        sheet.removeFromSuperview()
        if recycled.count < 2 { recycled.append(sheet) }
    }

    private func displaySheets(refine: Bool = false) {
        guard !pages.isEmpty, layout.count == pages.count, lastViewport != .zero else { return }
        let margin: CGFloat = 128
        let first = layout.nearest((bounds.minY - margin) / zoomScale)
        let last = layout.nearest((bounds.maxY + margin) / zoomScale)
        for index in sheets.keys where index < first || index > last {
            recycle(index)
        }
        for index in first...last {
            let existing = sheets[index]
            let sheet = existing ?? makeSheet(index)
            if existing == nil { sheets[index] = sheet }
            let frame = layout.frame(index)
            let resized = sheet.frame.size != frame.size
            if sheet.frame != frame { sheet.frame = frame }
            let view = sheet.ink
            if resized || existing == nil {
                view.apply(renderScale: layout.width / max(1, pages[index].width))
            }
            if resized || existing == nil || refine { view.finishZoom(zoomScale) }
            if refine { view.refine(visible: convert(bounds, to: view), zoom: zoomScale) }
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

        for sheet in sheets.values { configure(sheet.ink) }

        if !wasConfigured || previous.acceptsFingerInput != newConfig.acceptsFingerInput {
            panGestureRecognizer.minimumNumberOfTouches = newConfig.acceptsFingerInput ? 2 : 1
        }
        if !wasConfigured || previous.fitRequest != newConfig.fitRequest {
            fitWholePage = !newConfig.fitWidth
            resetZoom = true
        } else if previous.zoomSteps != newConfig.zoomSteps {
            zoomPaper(steps: newConfig.zoomSteps - previous.zoomSteps)
        }
        if resetZoom || previous.sidePadding != newConfig.sidePadding {
            needsReflow = true
            setNeedsLayout()
        }
    }

    private func reportZoom() {
        let value = Int((zoomScale * 100).rounded())
        guard value != lastReportedZoom else { return }
        lastReportedZoom = value
        // Layout and representable updates must not publish SwiftUI state synchronously.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lastReportedZoom == value else { return }
            self.onZoom?(value)
        }
    }

    /// Hold the initial gap during a live UIKit pinch. At rest, restore
    /// 12 screen points per gap without moving the page under the anchor.
    private func sizePaper() {
        layout.gap = gap / zoomScale
        let size = layout.size
        let scaled = CGSize(width: size.width * zoomScale, height: size.height * zoomScale)
        paperView.bounds = CGRect(origin: .zero, size: size)
        paperView.center = CGPoint(x: scaled.width / 2, y: scaled.height / 2)
        contentSize = scaled
        updateInsets()
    }

    private func zoomPaper(steps: Int) {
        let before = zoomScale
        let target = min(maximumZoomScale, max(minimumZoomScale, before * pow(1.25, CGFloat(steps))))
        guard before != target, !resetting, bounds.width > 0 else { return }
        let visible = bounds.intersection(CGRect(origin: .zero, size: contentSize))
        guard !visible.isNull else { return }
        let anchor = CGPoint(x: (visible.minX...visible.maxX).contains(bounds.midX) ? bounds.midX : visible.midX,
                             y: (visible.minY...visible.maxY).contains(bounds.midY) ? bounds.midY : visible.midY)
        let previous = contentOffset
        let oldLayout = layout
        resetting = true
        fitWholePage = false
        lockedX = nil
        appendOnRelease = false
        setZoomScale(target, animated: false)
        sizePaper()
        let delta = zoomScale / before - 1
        let x = previous.x + anchor.x * delta
        let y = previous.y + layout.remap(anchor.y / before, from: oldLayout) * zoomScale - anchor.y
        let right = contentSize.width - bounds.width + contentInset.right
        setContentOffset(CGPoint(x: max(-contentInset.left, min(x, right)),
                                 y: min(bottomY, max(topY, y))), animated: false)
        readingOffset = contentOffset
        displaySheets(refine: true)
        resetting = false
        reportZoom()
    }

    func sync(notebook: Notebook, token: Int, jump: Int) {
        guard !notebook.pages.isEmpty else { return }
        let index = notebook.currentPageIndex
        let reload = loadedToken != token
        let changed = pages.count != notebook.pages.count || (reload &&
            !pages.elementsEqual(notebook.pages, by: { $0.id == $1.id && $0.width == $1.width && $0.height == $1.height }))
        let previous = pages
        pages = notebook.pages
        current = index
        if changed {
            for i in sheets.keys { recycle(i) }
            // layoutSubviews still needs the old width to remap the reader's
            // horizontal position on append, delete, undo and redo.
            var updated = PaperStack(pages)
            updated.width = layout.width
            updated.gap = layout.gap
            layout = updated
            needsReflow = true
            pendingReveal = nil
        } else if reload {
            for (i, sheet) in sheets where previous[i] != pages[i] {
                sheet.ink.load(page: pages[i])
                sheet.ink.refine(visible: convert(bounds, to: sheet.ink), zoom: zoomScale)
            }
        }
        // A stroke on a partially visible neighbour, and undoing that stroke,
        // must leave the seam at the same position.
        if changed || loadedJump != jump || (reload && !isVisible(index)) {
            pendingJump = true
            pendingReveal = nil
            needsReflow = needsReflow || fitWholePage
        }
        if config.revealRequest != lastRevealRequest, let source = config.revealSource,
           let target = pages.firstIndex(where: { $0.id == source.pageID }) {
            lastRevealRequest = config.revealRequest
            pendingReveal = (target, source.center)
        }
        loadedJump = jump
        loadedToken = token
        if needsReflow || pendingJump || pendingReveal != nil { setNeedsLayout() }
    }

    // MARK: Layout

    private func isVisible(_ index: Int) -> Bool {
        let frame = layout.frame(index)
        return frame.maxY * zoomScale > bounds.minY + 0.5 && frame.minY * zoomScale < bounds.maxY - 0.5
    }

    private var topY: CGFloat { -contentInset.top }
    private var bottomY: CGFloat { max(topY, contentSize.height + contentInset.bottom - bounds.height) }

    private func updateInsets() {
        // Extra room on each side lets a left- or right-handed writer keep
        // the page off-centre. A smaller sheet can also move vertically.
        let room = bounds.width - contentSize.width
        let side = max(0, room) + 0.32 * min(bounds.width, contentSize.width)
        let vertical = max(gap, bounds.height - contentSize.height - gap)
        let inset = UIEdgeInsets(top: vertical, left: side, bottom: vertical, right: side)
        if contentInset != inset { contentInset = inset }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard !resetting, !pages.isEmpty, size.width > 40, size.height > 40,
              size != lastViewport || pendingJump || resetZoom || needsReflow || pendingReveal != nil else { return }
        resetting = true
        defer { resetting = false }
        let oldLayout = layout
        let center = (readingOffset.x + lastViewport.width / 2) / (layout.width * zoomScale)
        let top = (readingOffset.y + gap) / zoomScale
        let recenter = resetZoom || lastViewport == .zero
        lockedX = nil
        appendOnRelease = false
        hint.isHidden = true
        if size != lastViewport || resetZoom || needsReflow {
            let previousZoom = zoomScale
            lastViewport = size
            if resetZoom || pendingJump { fitReference = current }
            setZoomScale(1, animated: false)
            layout.width = max(1, size.width - config.sidePadding * 2)
            let whole = min(1, (size.height - 2 * gap) / layout.frame(fitReference).height)
            minimumZoomScale = min(0.35, whole)
            sizePaper()
            setZoomScale(fitWholePage ? whole : resetZoom ? 1 : previousZoom, animated: false)
            sizePaper()
        }

        updateInsets()
        var x = recenter ? (contentSize.width - size.width) / 2 : center * contentSize.width - size.width / 2
        let y: CGFloat
        if let target = pendingReveal {
            let pageScale = contentSize.width / max(1, pages[target.index].width)
            let origin = layout.frame(target.index).minY * zoomScale
            let excess = contentSize.width - size.width
            x = excess <= 0 ? excess / 2 : min(excess, max(0, target.point.x * pageScale - size.width / 2))
            y = contentSize.height + 2 * gap <= size.height ? (contentSize.height - size.height) / 2 :
                min(bottomY, max(topY, origin + target.point.y * pageScale - size.height / 2))
            pendingReveal = nil
        } else if contentSize.height + 2 * gap <= size.height && (recenter || pendingJump || fitWholePage) {
            y = (contentSize.height - size.height) / 2
        } else if pendingJump || recenter {
            let page = layout.frame(current)
            let padding = max(gap, (size.height - page.height * zoomScale) / 2)
            y = min(bottomY, max(topY, page.minY * zoomScale - padding))
        } else {
            y = min(bottomY, max(topY, layout.remap(top, from: oldLayout) * zoomScale - gap))
        }
        let boundedX = max(-contentInset.left, min(x, contentSize.width - size.width + contentInset.right))
        setContentOffset(CGPoint(x: boundedX, y: y), animated: false)
        readingOffset = contentOffset
        pendingJump = false
        resetZoom = false
        needsReflow = false
        displaySheets(refine: true)
        reportZoom()
    }

    // MARK: Direct manipulation

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paperView }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        guard !resetting else { return }
        drawingView?.cancelFingerInput()
        fitWholePage = false
        pinchInDrag = true
        pinchAnchorY = nil
        lockedX = nil
        appendOnRelease = false
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !resetting else { return }
        updateInsets()
        displaySheets()
        if isZooming {
            if let pinch = pinchGestureRecognizer, pinch.numberOfTouches >= 2 {
                pinchAnchorY = pinch.location(in: self).y - bounds.minY
            }
            showHint("\(Int((zoomScale * 100).rounded()))%", above: true)
        }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard !resetting else { return }
        hint.isHidden = true
        resetting = true
        let oldLayout = layout
        let pivot = pinchAnchorY ?? bounds.height / 2
        pinchAnchorY = nil
        let anchor = (bounds.minY + pivot) / zoomScale
        let x = contentOffset.x
        sizePaper()
        let y = layout.remap(anchor, from: oldLayout) * zoomScale - pivot
        setContentOffset(CGPoint(x: x, y: min(bottomY, max(topY, y))), animated: false)
        readingOffset = contentOffset
        displaySheets(refine: true)
        resetting = false
        followReader(settled: !isDragging && !isDecelerating)
        reportZoom()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        drawingView?.cancelFingerInput()
        pinchInDrag = isZooming || pinchGestureRecognizer?.state == .changed
        lockedX = !pinchInDrag && panGestureRecognizer.numberOfTouches == 1 ? contentOffset.x : nil
        armed = false
        appendOnRelease = false
    }

    private func showHint(_ text: String, above: Bool) {
        hint.text = text
        hint.sizeToFit()
        hint.bounds.size.width += 28
        hint.bounds.size.height += 12
        hint.layer.cornerRadius = hint.bounds.height / 2
        hint.center = CGPoint(x: bounds.midX, y: above ? bounds.minY + 30 : bounds.maxY - 30)
        hint.isHidden = false
    }

    private func followReader(settled: Bool) {
        guard !pages.isEmpty, !pendingJump, !needsReflow, pendingReveal == nil else { return }
        let index = layout.nearest(bounds.midY / zoomScale)
        if index != current || settled {
            current = index
            onRead?(pages[index].id, settled)
        }
        if settled {
            hint.isHidden = true
        } else if !isZooming && pages.count > 1 {
            showHint("\(index + 1) / \(pages.count)", above: false)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !resetting else { return }
        if panGestureRecognizer.numberOfTouches > 1 { lockedX = nil }
        if let x = lockedX, !isZooming, abs(contentOffset.x - x) > 0.01 {
            contentOffset.x = x
        }
        if bounds.size == lastViewport && (isDragging || isDecelerating || isZooming) {
            readingOffset = contentOffset
            displaySheets()
            followReader(settled: false)
        }
        guard isDragging, !pinchInDrag, !isZooming else { return }
        let pull = contentOffset.y - bottomY
        let delta = panGestureRecognizer.translation(in: self)
        let vertical = -delta.y > abs(delta.x)
        let ready = vertical && pull >= 52
        if !armed && ready { feedback.selectionChanged() }
        armed = ready
        if vertical && pull > 15 {
            showHint(ready ? "松手新建一页" : "继续上拉，新建一页", above: false)
        } else if pages.count == 1 {
            hint.isHidden = true
        }
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if let x = lockedX { targetContentOffset.pointee.x = x }
        guard !pinchInDrag, !isZooming, armed, contentOffset.y - bottomY >= 52,
              panGestureRecognizer.state != .cancelled else { return }
        appendOnRelease = true
        targetContentOffset.pointee = contentOffset
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        hint.isHidden = true
        if !decelerate {
            lockedX = nil
            if !isZooming {
                displaySheets(refine: true)
                followReader(settled: true)
            }
        }
        if appendOnRelease && !pinchInDrag && panGestureRecognizer.state != .cancelled {
            appendOnRelease = false
            onAppend?()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        lockedX = nil
        readingOffset = contentOffset
        displaySheets(refine: true)
        followReader(settled: true)
    }

    // MARK: Apple Pencil. Follow the action chosen in iPadOS Settings.

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        onPencilAction?(UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        onPencilAction?(UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        onPencilAction?(UIPencilInteraction.preferredSqueezeAction)
    }
}
