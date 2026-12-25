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
        menu.add(pinned ? "Don’t Always Show" : "Always Show") { pinned ? model.settings.unpin(entry.id) : model.pin(entry) }
        menu.add("Never Show") { model.settings.neverShow(app.bundleID) }
        menu.addItem(.separator())
        let running = model.apps.instance(of: app.bundleID)
        if let running, running.activationPolicy == .regular {
            if running.isHidden { menu.add("Show") { model.activate(entry) } } else { menu.add("Hide") { running.hide() } }
        }
        if let url = entry.url {
            menu.add("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        // Finder is always running; Apple's Dock doesn't offer to quit it either.
        if let running, app.bundleID != "com.apple.finder" { menu.add("Quit") { running.terminate() } }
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
    func add(_ title: String, _ run: @escaping () -> Void) { addItem(ActionItem(title, run)) }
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
