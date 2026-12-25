import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = DockModel()
    private(set) lazy var dock = DockController(model: model)
    private(set) lazy var settingsWindow = SettingsWindowController(model: model, delegate: self)
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.dock.toggleStowed() }
    #if DEBUG
    private var harness: DebugHarness?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        dock.openSettings = { [weak self] in self?.settingsWindow.show() }
        model.onSettingsChange = { [weak self] old in
            guard let self else { return }
            dock.settingsChanged()
            if old.hideShortcut != model.settings.hideShortcut { registerHotKey() }
        }
        model.start()
        dock.start()
        registerHotKey()
        #if DEBUG
        harness = DebugHarness(delegate: self)
        #endif
    }

    /// Opening Deck again (Spotlight, Finder…) shows Settings, so there's
    /// always a way back even when the dock is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.saveIfNeeded() }

    // MARK: Shortcut

    private func registerHotKey() {
        settingsWindow.state.shortcutRefused = !hotKey.register(model.settings.hideShortcut.combo)
    }

    /// Off while recording a new one, or the old one would fire.
    func pauseHotKey(_ paused: Bool) { paused ? _ = hotKey.register(nil) : registerHotKey() }

    /// Never on screen (Deck is a background app), but it's what makes ⌘W, ⌘Q
    /// and copy/paste work in Settings.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        submenu("Deck", [("Quit Deck", #selector(NSApplication.terminate(_:)), "q")])
        submenu("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                         ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        submenu("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}
