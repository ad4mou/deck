import AppKit

/// Which apps are running and which is in front. Event-driven: nothing here polls.
@MainActor
final class RunningApps {
    struct App: Equatable {
        var bundleID: String
        var url: URL
        /// Has a Dock icon of its own (not a background or menu bar app).
        var isRegular: Bool
    }

    private(set) var apps: [App] = []
    private(set) var frontID: String?
    var onChange: (() -> Void)?
    var onLaunch: ((NSRunningApplication) -> Void)?
    private var listObservation: NSKeyValueObservation?
    private var tokens: [NSObjectProtocol] = []

    func start() {
        // The list itself also covers menu bar apps, which post no launch notification.
        listObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let launched = name == NSWorkspace.didLaunchApplicationNotification
                    ? note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication : nil
                MainActor.assumeIsolated {
                    self?.refresh()
                    if let launched { self?.onLaunch?(launched) }
                }
            })
        }
        refresh()
    }

    func instance(of bundleID: String) -> NSRunningApplication? {
        let all = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { !$0.isTerminated }
        return all.first { $0.activationPolicy == .regular } ?? all.first
    }

    func isRunning(_ bundleID: String) -> Bool { apps.contains { $0.bundleID == bundleID } }

    private func refresh() {
        var seen: [String: Int] = [:]
        var list: [App] = []
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let id = app.bundleIdentifier, let url = app.bundleURL else { continue }
            let entry = App(bundleID: id, url: url, isRegular: app.activationPolicy == .regular)
            if let i = seen[id] {
                if entry.isRegular, !list[i].isRegular { list[i] = entry }
            } else {
                seen[id] = list.count
                list.append(entry)
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard list != apps || front != frontID else { return }
        apps = list
        frontID = front
        onChange?()
    }
}

/// Opens things the way Apple's Dock does.
@MainActor
enum Launcher {
    /// Brings an app to the front, starting it if needed.
    ///
    /// Deck is never the active app, and macOS can refuse `activate()` from a
    /// background app. Launch Services isn't refused, and it also asks an app
    /// with no open window to make one, like a click in Apple's Dock.
    static func open(app url: URL, running: NSRunningApplication?, completion: @escaping @MainActor (Bool) -> Void) {
        if let running, running.isHidden { running.unhide() }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: running?.bundleURL ?? url, configuration: config) { app, error in
            let opened = app != nil
            if let error { NSLog("Deck: could not open \(url.lastPathComponent): \(error.localizedDescription)") }
            Task { @MainActor in completion(opened) }
        }
    }

    static func open(_ files: [URL], with app: URL) {
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func hideOthers(besides bundleID: String) {
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.bundleIdentifier != bundleID { app.hide() }
    }

    /// Spreads out the front app's windows, minimised ones included.
    static func showAllWindows() {
        typealias Send = @convention(c) (CFString, Int) -> Void
        guard let send = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") else { return }
        unsafeBitCast(send, to: Send.self)("com.apple.expose.front.awake" as CFString, 0)
    }

    static func openTrash() { NSWorkspace.shared.open(Trash.url) }
}

@MainActor
enum Trash {
    static let url = URL.homeDirectory.appending(path: ".Trash")

    /// macOS doesn't let apps list the Trash without Full Disk Access, but the
    /// folder's link count (2 + its entries, on APFS) says if it's empty.
    static var isFull: Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        var ds = stat()
        let hasDSStore = lstat(url.appending(path: ".DS_Store").path, &ds) == 0
        return Int(info.st_nlink) - 2 - (hasDSStore ? 1 : 0) > 0
    }

    static var icon: NSImage {
        NSImage(named: isFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
    }
}
