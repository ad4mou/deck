import Foundation

/// Where everything sits. Pure arithmetic: the view draws from it and clicks
/// are resolved with it, so the two can't disagree.
struct DockLayout: Equatable, Sendable {
    var pinned: Int
    var open: Int
    /// The Trash, always last.
    var trash: Bool
    var icon: CGFloat
    var spacing: CGFloat

    /// Shrinks the icons if the dock would be wider than `maxWidth`.
    init(pinned: Int, open: Int, trash: Bool = false, icon: CGFloat, spacing: CGFloat, maxWidth: CGFloat = .infinity) {
        self.pinned = pinned
        self.open = open
        self.trash = trash
        self.icon = icon
        self.spacing = spacing
        if width > maxWidth, count > 0 {
            let scale = maxWidth / width
            self.icon = max(12, (icon * scale).rounded(.down))
            self.spacing = (spacing * scale).rounded(.down)
        }
    }

    var count: Int { pinned + open + (trash ? 1 : 0) }
    var slot: CGFloat { icon + spacing }
    var hasSeparator: Bool { pinned > 0 && open > 0 }
    /// Extra room between the two groups.
    var separatorWidth: CGFloat { hasSeparator ? 8 : 0 }

    var sidePadding: CGFloat { topPadding + 4 }
    var topPadding: CGFloat { (icon * 0.14).rounded() + 4 }
    var height: CGFloat { icon + 2 * topPadding }
    var width: CGFloat {
        guard count > 0 else { return icon + 2 * sidePadding }
        return 2 * sidePadding + CGFloat(count) * slot - spacing + separatorWidth
    }
    /// Concentric with the icons' own corners.
    var cornerRadius: CGFloat { (icon * 0.24 + topPadding).rounded() }

    enum Corner: Sendable { case left, right }

    /// The top corner at a point (y counts up from the dock's bottom edge).
    /// A thin area along the top, so grabbing it rarely competes with a click.
    func corner(x: CGFloat, y: CGFloat) -> Corner? {
        guard y > height - max(topPadding, 14), y <= height else { return nil }
        let reach = sidePadding + icon * 0.2
        if x >= 0, x < reach { return .left }
        if x <= width, x > width - reach { return .right }
        return nil
    }

    /// How much bigger the dock gets when a corner is dragged by this much
    /// (positive = outwards, up). The corner follows the mouse.
    func scale(draggedOut dx: CGFloat, up dy: CGFloat) -> CGFloat {
        let wide = dx / (width / 2), tall = dy / height
        return max(0.05, 1 + (abs(wide) > abs(tall) ? wide : tall))
    }

    /// Left edge of an icon.
    func x(_ index: Int) -> CGFloat {
        sidePadding + CGFloat(index) * slot + (index >= pinned ? separatorWidth : 0)
    }

    /// Also where the pinned group ends when there's no line to draw.
    var separatorX: CGFloat { x(pinned) - (spacing + separatorWidth) / 2 }

    /// The icon under `x`. Gaps belong to the nearest icon, so there are no dead spots.
    func index(at x: CGFloat) -> Int? {
        guard x >= 0, x <= width else { return nil }
        return (0..<count).min { abs(self.x($0) + icon / 2 - x) < abs(self.x($1) + icon / 2 - x) }
    }

    /// The two ends, and the line between the groups.
    func isOnBackground(_ x: CGFloat) -> Bool {
        x < sidePadding || x > width - sidePadding || (hasSeparator && abs(x - separatorX) <= separatorWidth / 2)
    }

    /// Where a dragged icon would land among the pinned ones (0…pinned).
    func dropIndex(at x: CGFloat) -> Int {
        min(max(0, Int(((x - sidePadding + spacing / 2) / slot).rounded(.down))), pinned)
    }
}
