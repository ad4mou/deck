import AppKit
import SwiftUI

/// Shown once, the first time Deck opens: the dock starts hidden at the screen
/// edge, so a new user would otherwise see nothing.
@MainActor
final class WelcomeWindowController {
    private(set) var window: NSWindow?

    /// `hideDock` only runs if the user clicks the button. Closing the window keeps both.
    func show(asksAboutDock: Bool, accent: Color, hideDock: @escaping () -> Void) {
        let view = WelcomeView(asksAboutDock: asksAboutDock) { [weak self] hide in
            self?.window?.close()
            if hide { hideDock() }
        }
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Welcome to Deck"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view.tint(accent))
        w.setContentSize(w.contentView?.fittingSize ?? .zero)
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }
}

struct WelcomeView: View {
    let asksAboutDock: Bool
    /// true = hide Apple's Dock.
    let done: (Bool) -> Void
    @State private var startsAtLogin = LoginItem.isOn
    @State private var loginProblem: String?

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            VStack(spacing: 6) {
                Text("Welcome to Deck.").font(.title2.bold())
                Text("Touch the bottom edge of your screen to show it.")
            }
            if asksAboutDock {
                VStack(spacing: 6) {
                    Text("Hide Apple's Dock?").font(.headline)
                    Text("Otherwise both appear in the same place. You can change this at any time, and quitting Deck brings it back.")
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            VStack(spacing: 4) {
                Toggle("Start Deck at login", isOn: Binding(get: { startsAtLogin }, set: { on in
                    loginProblem = LoginItem.set(on)
                    startsAtLogin = LoginItem.isOn
                }))
                if let loginProblem { Text(loginProblem).font(.caption).foregroundStyle(.orange) }
            }
            HStack(spacing: 10) {
                if asksAboutDock {
                    Button("Keep both") { done(false) }
                    Button("Hide Apple's Dock") { done(true) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { done(false) }.keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(width: 410)
    }
}
