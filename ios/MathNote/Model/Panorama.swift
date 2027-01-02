import Foundation

/// Reading aligns the page and its answer. Main centres the chat between its neighbours.
enum Viewpoint { case notes, reading, main, mainStart, side }

struct Dividers {
    var first: CGFloat = 0
    var second: CGFloat = 0
    var extra: CGFloat = 0
    static let zero = Dividers()
}

struct Panorama {
    var open = false
    var focus = Viewpoint.reading
    var progress: CGFloat?
    var fit = false
    var wide = Dividers.zero
    var fitted = Dividers.zero

    mutating func show(_ target: Viewpoint) {
        open = true
        focus = target
        progress = nil
    }

    mutating func pan(_ layout: PaneLayout, to x: CGFloat) {
        guard layout.range > 0 else { return }
        let value = min(layout.range, max(0, x))
        progress = value / layout.range
        focus = value < layout.mainCenter / 2 ? .notes :
            value > (layout.mainCenter + layout.range) / 2 ? .side : .main
    }

    mutating func slide(width: CGFloat, fraction: CGFloat) {
        if width >= 920 { fit = false }
        let frame = PaneLayout(width: width, state: self)
        pan(frame, to: fraction * frame.range)
    }

    static func snapPoints(_ frame: PaneLayout) -> [(Viewpoint, CGFloat)] {
        guard frame.range > 0 else { return [] }
        let threshold = min(48, max(24, frame.range * 0.07))
        let candidates: [(Viewpoint, CGFloat)] = [
            (.notes, 0), (.side, frame.range),
            (.reading, min(frame.range, max(0, frame.mainX + frame.main - frame.width))),
            (.mainStart, min(frame.range, max(0, frame.mainX))),
        ]
        var points: [(Viewpoint, CGFloat)] = []
        for (focus, x) in candidates {
            if points.contains(where: { abs($0.1 - x) < threshold * 2.4 }) { continue }
            points.append((focus, x))
        }
        return points
    }

    static func nearSnapPoint(_ frame: PaneLayout) -> Bool {
        guard frame.range > 0 else { return false }
        let threshold = min(48, max(24, frame.range * 0.07))
        return snapPoints(frame).contains { abs($0.1 - frame.offset) < threshold }
    }

    /// Track freely until release. Save an aligned edge across window resizes.
    mutating func settleSlider(width: CGFloat) {
        guard open, progress != nil else { return }
        let frame = PaneLayout(width: width, state: self)
        guard frame.range > 0 else { return }
        let threshold = min(48, max(24, frame.range * 0.07))
        var distance = threshold
        var target: Viewpoint?
        for (edge, x) in Self.snapPoints(frame) {
            let delta = abs(frame.offset - x)
            if delta < distance { distance = delta; target = edge }
        }
        if let target { show(target) }
    }

    /// Once the answer reaches its minimum width, extend the strip instead
    /// of restricting the notebook. Keep the current camera offset in points.
    mutating func resize(_ frame: PaneLayout, first: Bool, delta: CGFloat) {
        let distance = frame.limit(first: first, delta: delta)
        let extra = first ? max(0, frame.extra + min(0, distance) +
                                max(0, distance - (frame.main - frame.minChat))) : frame.extra
        let shifts = Dividers(first: (frame.note - frame.baseNote + (first ? distance : 0)) / frame.width,
                              second: (frame.baseChat - frame.side + (first ? 0 : distance)) / frame.width,
                              extra: extra / frame.width)
        if frame.fitted {
            fitted = shifts
        } else {
            wide = shifts
            let range = frame.range + extra - frame.extra
            progress = range > 0 ? min(1, frame.offset / range) : nil
        }
    }
}

struct PaneLayout {
    let width: CGFloat
    let gap: CGFloat = 12
    let inset: CGFloat
    let canFit: Bool
    let fitted: Bool
    let baseNote: CGFloat
    let baseChat: CGFloat
    let minChat: CGFloat
    let minNote: CGFloat
    let extra: CGFloat
    let note: CGFloat
    let main: CGFloat
    let side: CGFloat
    let offset: CGFloat
    let total: CGFloat
    let range: CGFloat
    let mainCenter: CGFloat
    var mainX: CGFloat { note + gap }
    var sideX: CGFloat { mainX + main + gap }

    init(width viewport: CGFloat, state: Panorama) {
        inset = state.open ? gap : 0
        width = max(1, viewport - 2 * inset)
        minChat = min(280, width)
        minNote = min(300, width)
        canFit = viewport >= 920
        fitted = state.fit && canFit
        if fitted {
            baseChat = max(284, (width - gap * 2) * 0.285)
            baseNote = width - gap * 2 - 2 * baseChat
        } else if viewport >= 740 {
            baseChat = min(540, max(320, (width - gap) * 0.36))
            baseNote = width - gap - baseChat
        } else {
            baseChat = max(minChat, min(width - 24, max(340, width * 0.6)))
            baseNote = max(minNote, width - min(60, width * 0.08))
        }
        let shifts = fitted ? state.fitted : state.wide
        let base = baseNote + baseChat * 2
        let available = fitted ? base : min(3 * width, base + shifts.extra * width)
        extra = max(0, available - base)
        note = state.open ? max(minNote, available - 2 * width,
                                 min(width, available - 2 * minChat, baseNote + shifts.first * width)) : width
        side = max(minChat, available - note - width,
                   min(width, available - note - minChat, baseChat - shifts.second * width))
        main = state.open ? available - note - side : baseChat
        total = fitted || !state.open ? width : available + 2 * gap
        range = max(0, total - width)
        mainCenter = min(range, max(0, note + gap + (main - width) / 2))
        if range == 0 {
            offset = 0
        } else if let progress = state.progress {
            offset = progress * range
        } else {
            switch state.focus {
            case .notes: offset = 0
            case .reading: offset = max(0, note + gap + main - width)
            case .main: offset = mainCenter
            case .mainStart: offset = min(range, note + gap)
            case .side: offset = range
            }
        }
    }

    func limit(first: Bool, delta: CGFloat) -> CGFloat {
        if first && !fitted && delta > 0 && note + delta >= width - 44 { return width - note }
        let low = first ? max(minNote - note, main - width - extra) : max(minChat - main, side - width)
        let high = first ? min(width - note, fitted ? main - minChat : width) : min(width - main, side - minChat)
        return min(max(0, high), max(min(0, low), delta))
    }
}
