import CoreGraphics

enum ArrowDirection {
    case left, right, up, down
}

/// The grid of equally sized cards. Pure arithmetic, so the panel never has to measure its views.
struct SwitcherLayout: Equatable {
    static let cardSpacing: CGFloat = 24
    static let headerHeight: CGFloat = 35
    static let headerSpacing: CGFloat = 4
    static let minimumPreviewWidth: CGFloat = 140
    /// From the edge of the visible background to the first card.
    static let contentInset: CGFloat = 16
    /// Transparent margin around the background, so its glass edge is not cut off.
    static let panelMargin: CGFloat = 26

    let count: Int
    let columns: Int
    let previewSize: CGSize

    /// Fits as many columns as `limit` and the available width allow.
    init(count: Int, previewSize: CGSize, limit: Int, availableWidth: CGFloat) {
        self.count = count
        self.previewSize = previewSize
        let margins = 2 * (Self.contentInset + Self.panelMargin)
        let fitting = Int((availableWidth - margins + Self.cardSpacing) / (previewSize.width + Self.cardSpacing))
        columns = max(1, min(limit, fitting))
    }

    /// Makes the previews smaller step by step until all of them fit on the screen. Below a readable size the list scrolls instead.
    /// Without a limit the list stays narrow enough to take in at a glance, and uses the whole width only when it has to.
    static func fitting(count: Int, previewSize: CGSize, limit: Int?, screen: CGSize) -> SwitcherLayout {
        if limit == nil {
            let comfortable = SwitcherLayout(count: count, previewSize: previewSize, limit: 8, availableWidth: screen.width)
            if comfortable.panelSize.height <= screen.height { return comfortable }
        }
        let limit = limit ?? .max
        var size = previewSize
        while true {
            let layout = SwitcherLayout(count: count, previewSize: size, limit: limit, availableWidth: screen.width)
            if layout.panelSize.height <= screen.height || size.width * 0.9 < minimumPreviewWidth { return layout }
            size = CGSize(width: size.width * 0.9, height: size.height * 0.9)
        }
    }

    var rows: [Range<Int>] {
        stride(from: 0, to: count, by: columns).map { $0 ..< min($0 + columns, count) }
    }

    var panelSize: CGSize {
        let cardHeight = Self.headerHeight + Self.headerSpacing + previewSize.height
        let margins = 2 * (Self.contentInset + Self.panelMargin)
        func extent(_ count: Int, _ length: CGFloat) -> CGFloat {
            CGFloat(count) * length + CGFloat(max(0, count - 1)) * Self.cardSpacing + margins
        }
        return CGSize(width: extent(min(count, columns), previewSize.width), height: extent(rows.count, cardHeight))
    }

    /// Left and right run through all windows; up and down keep the column where possible. Both wrap around.
    func index(from index: Int, moving direction: ArrowDirection) -> Int {
        guard count > 0 else { return index }
        switch direction {
        case .left: return (index - 1 + count) % count
        case .right: return (index + 1) % count
        case .up, .down:
            let rows = rows
            let row = index / columns
            let target = rows[(row + (direction == .down ? 1 : rows.count - 1)) % rows.count]
            return min(target.lowerBound + index % columns, target.upperBound - 1)
        }
    }
}
