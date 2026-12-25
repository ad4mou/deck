import AppKit
import SwiftUI

@MainActor
@Observable
final class SettingsWindowState {
    /// macOS refused the shortcut, usually because another app has it.
    var shortcutRefused = false
    var tab = SettingsView.Tab.apps
}

@MainActor
final class SettingsWindowController {
    let state = SettingsWindowState()
    private let model: DockModel
    private weak var delegate: AppDelegate?
    private(set) var window: NSWindow?

    init(model: DockModel, delegate: AppDelegate) {
        self.model = model
        self.delegate = delegate
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    #if DEBUG
    func showBehind() {
        window = window ?? makeWindow()
        window?.orderBack(nil)
    }
    #endif

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Deck Settings"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.contentMinSize = NSSize(width: 440, height: 420)
        w.contentView = NSHostingView(rootView: SettingsView(model: model, state: state) { [weak self] in
            self?.delegate?.pauseHotKey($0)
        })
        w.center()
        return w
    }
}
