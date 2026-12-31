import Foundation

/// User settings, saved as readable JSON in
/// `~/Library/Application Support/Deck/settings.json`.
struct DeckSettings: Codable, Equatable, Sendable {
    enum Visibility: String, Codable, CaseIterable, Sendable {
        /// Always on screen.
        case always
        /// Hidden until the mouse touches the bottom edge.
        case edge
        /// On screen unless a window covers it.
        case uncovered
    }

    struct Shortcut: Codable, Equatable, Sendable { var combo: KeyCombo? }

    /// Always in the dock, in this order. The Trash is always last.
    var items: [DockItem] = [.app("com.apple.finder"), .app("com.apple.Safari"), .app("com.apple.iCal"),
                             .app("com.apple.Notes"), .trash] {
        didSet { keepTrashLast() }
    }
    /// Bundle IDs that never appear, even while open.
    var neverShow: [String] = []
    /// Apps in neither list appear on the right while they're open.
    var showOpenApps = true
    /// Bundle ID → desktop, for apps set from Deck's menu.
    var desktops: [String: DesktopChoice] = [:]
    /// Unread counts on icons. Needs the Accessibility permission.
    var showBadges = true
    var iconSize = 54.0
    var spacing = 14.0
    var visibility = Visibility.edge
    /// Hides Apple's Dock while Deck is open.
    var hidesAppleDock = false
    /// Hides Deck completely, until pressed again.
    var hideShortcut = Shortcut(combo: KeyCombo("d", option: true, control: true))
    /// Hidden with the shortcut. Saved, so it stays hidden after a restart.
    var isStowed = false
    var theme = ThemeSettings()

    static let iconSizes = 20.0...128.0
    static let spacings = 0.0...48.0

    init() {}

    // Tolerant: a missing or unreadable field keeps its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = c.value(.items, items)
        neverShow = c.value(.neverShow, neverShow)
        showOpenApps = c.value(.showOpenApps, showOpenApps)
        desktops = c.value(.desktops, desktops)
        showBadges = c.value(.showBadges, showBadges)
        iconSize = c.value(.iconSize, iconSize).clamped(to: Self.iconSizes)
        spacing = c.value(.spacing, spacing).clamped(to: Self.spacings)
        visibility = c.value(.visibility, visibility)
        hidesAppleDock = c.value(.hidesAppleDock, hidesAppleDock)
        hideShortcut = c.value(.hideShortcut, hideShortcut)
        isStowed = c.value(.isStowed, isStowed)
        theme = c.value(.theme, theme)
        var seen = Set<String>()
        items = items.filter { seen.insert($0.id).inserted }
        keepTrashLast() // didSet doesn't run in an initialiser
    }

    // MARK: Editing

    private mutating func keepTrashLast() {
        guard let i = items.firstIndex(of: .trash), i != items.count - 1 else { return }
        items.append(items.remove(at: i))
    }

    func isPinned(_ id: String) -> Bool { items.contains { $0.id == id } }

    /// Pins an item, or moves it if it's already there. `index` counts the
    /// other items `visibleIDs` lists (what's on screen); nil = at the end.
    mutating func pin(_ item: DockItem, at index: Int? = nil, among visibleIDs: [String]? = nil) {
        let existing = items.first { $0.id == item.id }
        items.removeAll { $0.id == item.id }
        if let id = item.bundleID { neverShow.removeAll { $0 == id } }
        let others = (visibleIDs ?? items.map(\.id)).filter { $0 != item.id }
        var position = items.count
        if let index, index < others.count, let i = items.firstIndex(where: { $0.id == others[index] }) {
            position = i
        }
        items.insert(existing ?? item, at: position)
    }

    mutating func unpin(_ id: String) { items.removeAll { $0.id == id } }

    mutating func neverShow(_ bundleID: String) {
        unpin(DockItem.appID(bundleID))
        if !neverShow.contains(bundleID) { neverShow.append(bundleID) }
    }
}

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// Reads and writes the settings file.
struct SettingsStore: Sendable {
    let url: URL

    static let standard: SettingsStore = {
        #if DEBUG
        let folder = "Deck Debug"
        #else
        let folder = "Deck"
        #endif
        return SettingsStore(url: .applicationSupportDirectory.appending(path: "\(folder)/settings.json"))
    }()

    func load() -> DeckSettings {
        guard let data = try? Data(contentsOf: url) else { return DeckSettings() }
        do {
            return try JSONDecoder().decode(DeckSettings.self, from: data)
        } catch {
            // Not valid JSON (a hand edit gone wrong?): keep a copy, don't overwrite it.
            let backup = url.deletingLastPathComponent().appending(path: "settings.broken.json")
            try? data.write(to: backup, options: .atomic)
            return DeckSettings()
        }
    }

    func save(_ settings: DeckSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(settings).write(to: url, options: .atomic)
        } catch {
            NSLog("Deck: could not save settings: \(error)")
        }
    }
}
