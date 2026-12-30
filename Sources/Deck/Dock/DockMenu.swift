import AppKit
import UniformTypeIdentifiers

/// The right-click menus.
@MainActor
enum DockMenu {
    static func make(for entry: DockEntry?, model: DockModel, controller: DockController) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let entry { addItems(for: entry, to: menu, model: model) }
        if menu.items.isEmpty == false { menu.addItem(.separator()) }
        menu.add("Add App…") { AppPicker.pick { urls in urls.compactMap(model.entry(forAppAt:)).forEach { model.pin($0) } } }
        let shortcut = model.settings.hideShortcut.combo?.displayString
        // Without a shortcut, reopening Deck brings it back too.
        menu.add("Hide Deck" + (shortcut.map { "  (\($0))" } ?? "")) { controller.toggleStowed() }
        menu.add("Deck Settings…") { controller.openSettings?() }
        if entry == nil { menu.add("Quit Deck") { NSApp.terminate(nil) } }
        return menu
    }

    private static func addItems(for entry: DockEntry, to menu: NSMenu, model: DockModel) {
        let pinned = model.settings.isPinned(entry.id)
        guard case .app(let app) = entry.item else {
            menu.add("Open") { model.activate(entry) }
            menu.add("Don’t Always Show") { model.settings.unpin(entry.id) }
            return
        }
        let running = model.apps.instance(of: app.bundleID)
        let isOpen = running?.activationPolicy == .regular
        if let running, isOpen { addWindows(of: running, entry: entry, to: menu, model: model) }

        menu.add(pinned ? "Don’t Always Show" : "Always Show") { pinned ? model.settings.unpin(entry.id) : model.pin(entry) }
        menu.add("Never Show") { model.settings.neverShow(app.bundleID) }
        let options = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
        options.submenu = optionsMenu(for: app, url: entry.url, model: model)
        menu.addItem(options)
        menu.addItem(.separator())

        guard let running else {
            menu.add("Open") { model.activate(entry) }
            return
        }
        if isOpen {
            menu.add("Show All Windows") { model.showAllWindows(of: entry) }
            if running.isHidden { menu.add("Show") { model.activate(entry) } } else { menu.add("Hide") { running.hide() } }
            menu.addAlternate("Hide Others") { Launcher.hideOthers(besides: app.bundleID) }
        }
        // Finder is always running; Apple's Dock doesn't offer to quit it either.
        if app.bundleID != "com.apple.finder" {
            menu.add("Quit") { running.terminate() }
            menu.addAlternate("Force Quit") { running.forceTerminate() }
        }
    }

    /// The app's windows: ✓ is the one in front, ◆ a minimised one.
    private static func addWindows(of app: NSRunningApplication, entry: DockEntry, to menu: NSMenu, model: DockModel) {
        guard Accessibility.isAllowed else {
            menu.add("List Windows Here…") { Accessibility.request() }
            return menu.addItem(.separator())
        }
        let windows = AppWindows.list(of: app.processIdentifier)
        for window in windows.prefix(30) {
            let title = window.title.isEmpty ? entry.name : window.title
            let item = menu.add(title.count > 60 ? title.prefix(40) + "…" + title.suffix(18) : title) { model.open(window, of: entry) }
            if window.isMinimized {
                item.mixedStateImage = NSImage(systemSymbolName: "diamond.fill", accessibilityDescription: "Minimised")?
                    .withSymbolConfiguration(.init(pointSize: 7, weight: .regular))
                item.state = .mixed
            } else if window.isMain, app.isActive {
                item.state = .on
            }
        }
        if !windows.isEmpty { menu.addItem(.separator()) }
    }

    private static func optionsMenu(for app: DockItem.AppItem, url: URL?, model: DockModel) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let url {
            menu.add("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        // macOS only lets an app change its own login entry, so this leads to the list.
        menu.add("Login Items Settings…") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
        }
        guard Desktops.isAvailable else { return menu }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Assign To"))
        let choice = model.desktop(for: app.bundleID), current = Desktops.current
        func add(_ title: String, _ new: DesktopChoice) {
            menu.add(title) { model.setDesktop(new, for: app.bundleID) }.state = choice == new ? .on : .off
        }
        add("All Desktops", .all)
        if let current { add("This Desktop", .one(current.id)) }
        // Somewhere else: say where.
        if case .one(let id) = choice, id != current?.id, let desktop = Desktops.all.first(where: { $0.id == id }) {
            add("Desktop \(desktop.number)", choice)
        }
        add("None", .none)
        return menu
    }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }
    @objc private func fire() { run() }
}

extension NSMenu {
    @discardableResult
    func add(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let item = ActionItem(title, run)
        addItem(item)
        return item
    }

    /// `size` also counts the ⌥ items, which take no room.
    var visibleHeight: CGFloat {
        // Hiding them doesn't change `size`; taking them out does.
        let all = items
        items = all.filter { !$0.isAlternate }
        defer { items = all }
        return size.height
    }

    /// Replaces the item above it while ⌥ is held.
    func addAlternate(_ title: String, _ run: @escaping () -> Void) {
        let item = add(title, run)
        item.isAlternate = true
        item.keyEquivalentModifierMask = .option
    }
}

@MainActor
enum AppPicker {
    /// Asks for one or more apps, starting in Applications.
    static func pick(_ done: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { if $0 == .OK { done(panel.urls) } }
    }
}
