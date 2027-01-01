import Foundation

/// Unscaled UIScrollView content coordinates. Only the normalized heights
/// depend on the page list, so rotating or dragging a divider is O(1).
struct PaperStack {
    private var starts: [CGFloat] = [0]
    var width: CGFloat = 1
    var gap: CGFloat = 12
    var count: Int { starts.count - 1 }
    var size: CGSize {
        CGSize(width: width, height: starts[count] * width + CGFloat(max(0, count - 1)) * gap)
    }

    init(_ pages: [NotePage] = []) {
        starts.reserveCapacity(pages.count + 1)
        for page in pages {
            starts.append(starts[starts.count - 1] + max(1, page.height) / max(1, page.width))
        }
    }

    func frame(_ index: Int) -> CGRect {
        CGRect(x: 0, y: starts[index] * width + CGFloat(index) * gap, width: width,
               height: (starts[index + 1] - starts[index]) * width)
    }

    /// At the middle of a gap the active thumbnail changes. The actual gap
    /// has no drawing view, so a pen landing there cannot mark either page.
    func nearest(_ y: CGFloat) -> Int {
        var low = 0
        var high = count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] * width + (CGFloat(mid) - 0.5) * gap <= y {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }

    /// Preserve a point on the same sheet when zoom or the available width
    /// changes. Including the gaps in the scale would accumulate drift on
    /// later pages of a long textbook.
    func remap(_ y: CGFloat, from old: PaperStack) -> CGFloat {
        let index = old.nearest(y)
        let before = old.frame(index)
        let after = frame(index)
        // A pinch may be centred in the gap itself. Keep its fractional
        // position within that gap when restoring the 12-point spacing.
        if y < before.minY { return after.minY + (y - before.minY) * gap / old.gap }
        if y > before.maxY { return after.maxY + (y - before.maxY) * gap / old.gap }
        return after.minY + (y - before.minY) * width / old.width
    }
}
