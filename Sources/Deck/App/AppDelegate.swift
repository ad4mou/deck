import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = DockModel()
    private(set) lazy var dock = DockController(model: model)
    private(set) lazy var settingsWindow = SettingsWindowController(model: model, delegate: self)
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.dock.toggleStowed() }
    let welcome = WelcomeWindowController()
    private let appleDock = AppleDock.standard
    private let isFirstLaunch = !FileManager.default.fileExists(atPath: SettingsStore.standard.url.path)
    var isLoggingOut = false
    private var logoutObserver: NSObjectProtocol?
    #if DEBUG
    private var harness: DebugHarness?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        dock.openSettings = { [weak self] in self?.settingsWindow.show() }
        model.onSettingsChange = { [weak self] old in
            guard let self else { return }
            dock.settingsChanged()
            if old.hidesAppleDock != model.settings.hidesAppleDock { applyDockSwitch() }
            if old.hideShortcut != model.settings.hideShortcut { registerHotKey() }
        }
        model.start()
        dock.start()
        registerHotKey()
        // Also picks up after a crash: still hidden if the switch is on, put back if not.
        applyDockSwitch()
        watchForLogout()
        if isFirstLaunch {
            SettingsStore.standard.save(model.settings)
            welcome.show(asksAboutDock: !appleDock.isHiddenByUser, accent: model.settings.theme.accentColor) { [weak self] in
                self?.model.settings.hidesAppleDock = true
            }
        }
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

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Set when macOS quits Deck to log out, restart or shut down.
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
        if reason != nil { isLoggingOut = true }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.saveIfNeeded()
        if Self.restoresDock(isLoggingOut: isLoggingOut, startsAtLogin: LoginItem.isOn) { appleDock.restore() }
    }

    // MARK: Apple's Dock

    /// If Deck is about to be back after a restart, showing the Dock in between would only flicker.
    nonisolated static func restoresDock(isLoggingOut: Bool, startsAtLogin: Bool) -> Bool { !(isLoggingOut && startsAtLogin) }

    private func applyDockSwitch() {
        guard model.settings.hidesAppleDock else { return appleDock.restore() }
        if !appleDock.hide() { model.settings.hidesAppleDock = false }
    }

    /// Background apps can be killed at logout without being asked to quit, so
    /// put the Dock back as soon as macOS says it's logging out.
    private func watchForLogout() {
        logoutObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.logoutBegan() } }
    }

    private func logoutBegan() {
        guard Self.restoresDock(isLoggingOut: true, startsAtLogin: LoginItem.isOn) else { return }
        appleDock.restore()
        Task { // still here after a while: the logout was cancelled
            try? await Task.sleep(for: .seconds(60))
            applyDockSwitch()
        }
    }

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
