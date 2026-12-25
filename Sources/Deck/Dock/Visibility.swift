import AppKit

/// Everything that decides whether the dock is on screen.
struct VisibilityState: Equatable, Sendable {
    var mode = DeckSettings.Visibility.edge
    /// Hidden with the shortcut. Wins over everything.
    var isStowed = false
    var isHovering = false
    var isCovered = false
    /// A menu is open or an icon is being dragged.
    var isBusy = false
    /// Briefly shown after un-hiding, as confirmation.
    var isPeeking = false

    var shouldShow: Bool {
        if isStowed { return false }
        if isHovering || isBusy || isPeeking { return true }
        return switch mode {
        case .always: true
        case .edge: false
        case .uncovered: !isCovered
        }
    }
}

enum WindowCover {
    /// True if a normal window overlaps `area` (top-left origin, like CGWindow).
    /// Bounds and layers need no permission; only window titles would.
    static func isCovered(_ area: CGRect) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return isCovered(area, by: list, ownPID: ProcessInfo.processInfo.processIdentifier)
    }

    static func isCovered(_ area: CGRect, by windows: [[String: Any]], ownPID: Int32) -> Bool {
        windows.contains { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, (0...3).contains(layer), // normal and floating
                  (w[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.width > 40, bounds.height > 40
            else { return false }
            return bounds.intersects(area)
        }
    }
}
