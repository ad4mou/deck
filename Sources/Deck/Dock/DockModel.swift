import AppKit
import Observation

/// Something drawn in the dock right now.
struct DockEntry: Identifiable, Equatable {
    let item: DockItem
    let name: String
    let icon: NSImage
    var isRunning = false
    var url: URL?
    var id: String { item.id }
}

/// What the dock shows, from the settings and the running apps.
@MainActor
@Observable
final class DockModel {
    var settings: DeckSettings {
        didSet {
            guard settings != oldValue else { return }
            rebuild()
            scheduleSave()
            onSettingsChange?(oldValue)
        }
    }

    private(set) var pinned: [DockEntry] = []
    private(set) var open: [DockEntry] = []
    private(set) var trash: DockEntry?
    private(set) var frontID: String?
    private(set) var launching: Set<String> = []

    var hoveredID: String?
    var pressedID: String?
    /// Where the mouse is along the dock, for the light in the glass.
    var pointerX: CGFloat?
    /// The corner under the mouse, ready to be dragged to resize.
    var hotCorner: DockLayout.Corner?
    var isResizing = false
    /// Drives the entrance animation.
    var isRevealed = false
    var screenWidth: CGFloat = 1440

    /// An icon being dragged: one of the dock's, or an app coming from Finder.
    struct Drag: Equatable {
        var entry: DockEntry
        var target: Target
    }

    /// Where a dragged icon would land.
    enum Target: Equatable {
        case pinned(Int)
        /// Right of the line: only there while the app is open.
        case open
        case away
    }
    var drag: Drag?

    @ObservationIgnored let apps = RunningApps()
    @ObservationIgnored var onSettingsChange: ((DeckSettings) -> Void)?
    @ObservationIgnored var onLayoutChange: (() -> Void)?
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var infoCache: [String: AppInfo] = [:]

    init(store: SettingsStore = .standard) {
        self.store = store
        settings = store.load()
    }

    func start() {
        apps.onChange = { [weak self] in self?.rebuild() }
        apps.start()
        rebuild()
    }

    // MARK: Contents

    /// The pinned icons as drawn: while dragging, the gap is where the icon would land.
    var shownPinned: [DockEntry] {
        guard let drag else { return pinned }
        var list = pinned.filter { $0.id != drag.entry.id }
        if case .pinned(let i) = drag.target { list.insert(drag.entry, at: min(i, list.count)) }
        return list
    }

    var shownOpen: [DockEntry] {
        guard let drag else { return open }
        if drag.target == .open { return openEntries(besides: Set(pinned.map(\.id)).subtracting([drag.entry.id])) }
        return open.filter { $0.id != drag.entry.id }
    }

    var shown: [DockEntry] { shownPinned + shownOpen + (trash.map { [$0] } ?? []) }

    /// Letting go now would take the dragged icon out of the dock.
    var dragRemoves: Bool {
        guard let drag, settings.isPinned(drag.entry.id) else { return false }
        return switch drag.target {
        case .pinned: false
        case .open: !shownOpen.contains { $0.id == drag.entry.id }
        case .away: true
        }
    }

    var layout: DockLayout {
        DockLayout(pinned: shownPinned.count, open: shownOpen.count, trash: trash != nil,
                   icon: settings.iconSize, spacing: settings.spacing, maxWidth: screenWidth - 40)
    }

    func rebuild() {
        let never = Set(settings.neverShow)
        let newPinned = settings.items.compactMap { item -> DockEntry? in
            switch item {
            case .app(let app):
                guard !never.contains(app.bundleID) else { return nil }
                return entry(for: app)
            case .trash, .unknown:
                return nil
            }
        }
        let newOpen = openEntries(besides: Set(newPinned.map(\.id)))
        let newTrash = settings.isPinned(DockItem.trash.id) ? Self.trashEntry : nil
        if newPinned != pinned { pinned = newPinned }
        if newOpen != open { open = newOpen }
        if newTrash != trash { trash = newTrash }
        let front = apps.frontID.map(DockItem.appID)
        if front != frontID { frontID = front }
        if !launching.isEmpty { launching = launching.filter { !apps.isRunning(String($0.dropFirst(4))) } }
        onLayoutChange?()
    }

    /// The Trash can fill up or empty without telling anyone; look when it matters.
    func refreshTrash() {
        guard let trash, trash.icon !== Trash.icon else { return }
        self.trash = Self.trashEntry
    }

    private static var trashEntry: DockEntry { DockEntry(item: .trash, name: "Trash", icon: Trash.icon) }

    /// Open apps that aren't pinned or on the Never show list.
    private func openEntries(besides pinnedIDs: Set<String>) -> [DockEntry] {
        guard settings.showOpenApps else { return [] }
        return apps.apps.compactMap { app in
            guard app.isRegular, !settings.neverShow.contains(app.bundleID),
                  !pinnedIDs.contains(DockItem.appID(app.bundleID)),
                  app.bundleID != Bundle.main.bundleIdentifier else { return nil }
            return entry(for: .init(bundleID: app.bundleID, path: app.url.path))
        }
    }

    // MARK: App details

    struct AppInfo { let url: URL; let name: String; let icon: NSImage }

    /// nil if the app isn't installed.
    func info(for app: DockItem.AppItem) -> AppInfo? {
        if let cached = infoCache[app.bundleID], FileManager.default.fileExists(atPath: cached.url.path) { return cached }
        var url = apps.apps.first { $0.bundleID == app.bundleID }?.url
        if url == nil, let path = app.path, Bundle(path: path)?.bundleIdentifier == app.bundleID {
            url = URL(filePath: path)
        }
        guard let url = url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else {
            infoCache[app.bundleID] = nil
            return nil
        }
        let info = AppInfo(url: url, name: Self.name(of: url), icon: NSWorkspace.shared.icon(forFile: url.path))
        infoCache[app.bundleID] = info
        return info
    }

    static func name(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func entry(for app: DockItem.AppItem) -> DockEntry? {
        guard let info = info(for: app) else { return nil }
        return DockEntry(item: .app(app), name: info.name, icon: info.icon,
                         isRunning: apps.isRunning(app.bundleID), url: info.url)
    }

    /// The entry an app from Finder would become.
    func entry(forAppAt url: URL) -> DockEntry? {
        guard let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
        return DockEntry(item: .app(.init(bundleID: id, path: url.path)), name: Self.name(of: url),
                         icon: NSWorkspace.shared.icon(forFile: url.path), isRunning: apps.isRunning(id), url: url)
    }

    // MARK: Actions

    func activate(_ entry: DockEntry) {
        switch entry.item {
        case .app(let app):
            guard let url = entry.url else { return }
            if !entry.isRunning {
                launching.insert(entry.id)
                // Never blink forever for an app that fails to start.
                Task { try? await Task.sleep(for: .seconds(10)); launching.remove(entry.id) }
            }
            Launcher.open(app: url, running: apps.instance(of: app.bundleID)) { [weak self] opened in
                if !opened { self?.launching.remove(entry.id); NSSound.beep() }
            }
        case .trash: Launcher.openTrash()
        case .unknown: break
        }
    }

    /// Scales icons and spacing together, up to the width of the screen.
    func resize(from start: DockLayout, by scale: CGFloat) {
        let icon = CGFloat(Double(start.icon * scale).rounded().clamped(to: DeckSettings.iconSizes))
        let fitted = DockLayout(pinned: start.pinned, open: start.open, trash: start.trash, icon: icon,
                                spacing: (start.spacing * icon / start.icon).rounded(), maxWidth: screenWidth - 40)
        var new = settings
        new.iconSize = Double(fitted.icon).clamped(to: DeckSettings.iconSizes)
        new.spacing = Double(fitted.spacing).clamped(to: DeckSettings.spacings)
        settings = new
    }

    func pin(_ entry: DockEntry, at index: Int? = nil) {
        settings.pin(entry.item, at: index, among: pinned.map(\.id))
    }

    /// Applies a finished drag.
    func commit(_ drag: Drag) {
        if case .pinned(let i) = drag.target { pin(drag.entry, at: i) }
        else if settings.isPinned(drag.entry.id) { settings.unpin(drag.entry.id) }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300)) // a slider drag is one save, not fifty
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Only with changes waiting, so quitting never undoes a hand edit of the file.
    func saveIfNeeded() { if saveTask != nil { saveNow() } }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        store.save(settings)
    }
}
