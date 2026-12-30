import AppKit
import ApplicationServices

/// One of another app's windows.
struct AppWindow {
    let element: AXUIElement
    let title: String
    let isMinimized: Bool
    let isMain: Bool
}

/// The Accessibility permission. Optional: without it there's no window list and no badges.
@MainActor
enum Accessibility {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own request, which leads to System Settings.
    static func request() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

extension AXUIElement {
    func value<T>(_ name: String, as type: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

/// Lists and opens other apps' windows. Needs Accessibility.
@MainActor
enum AppWindows {
    private typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias FromToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    // Private, but the only way to see windows on other desktops.
    private static let windowID = symbol("_AXUIElementGetWindow").map { unsafeBitCast($0, to: WindowID.self) }
    private static let fromToken = symbol("_AXUIElementCreateWithRemoteToken").map { unsafeBitCast($0, to: FromToken.self) }
    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) }

    static func list(of pid: pid_t) -> [AppWindow] {
        guard Accessibility.isAllowed else { return [] }
        // An app that hangs must not hang the menu.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        let app = AXUIElementCreateApplication(pid)
        var elements: [AXUIElement] = app.value(kAXWindowsAttribute) ?? []
        elements += elsewhere(pid, besides: Set(elements.compactMap(id)))
        let main: AXUIElement? = app.value(kAXMainWindowAttribute)
        return elements.compactMap { element in
            let minimized = element.value(kAXMinimizedAttribute, as: Bool.self) ?? false
            let title = element.value(kAXTitleAttribute, as: String.self) ?? ""
            let isStandard = element.value(kAXSubroleAttribute, as: String.self) == kAXStandardWindowSubrole
            guard minimized || isStandard else { return nil } // no palettes or popovers
            return AppWindow(element: element, title: title, isMinimized: minimized, isMain: main.map { CFEqual($0, element) } ?? false)
        }
    }

    /// Un-minimises a window if needed and puts it in front of the app's others.
    static func raise(_ window: AppWindow) {
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
    }

    private static func id(_ element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let windowID, windowID(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// Accessibility only lists windows on the current desktop. The window server
    /// knows the others; their elements are found by trying the app's first few
    /// hundred element numbers, for at most a tenth of a second.
    private static func elsewhere(_ pid: pid_t, besides known: Set<CGWindowID>) -> [AXUIElement] {
        guard let fromToken, windowID != nil,
              let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        var missing = Set(list.compactMap { info -> CGWindowID? in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, !known.contains(id),
                  let bounds = info[kCGWindowBounds as String] as? [String: Double],
                  bounds["Width"] ?? 0 >= 100, bounds["Height"] ?? 0 >= 50, Desktops.hasDesktop(window: id) else { return nil }
            return id
        })
        var found: [AXUIElement] = []
        let deadline = ContinuousClock.now + .milliseconds(100)
        var number: UInt64 = 0
        while !missing.isEmpty, number < 1000, ContinuousClock.now < deadline {
            var token = Data()
            withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: number) { token.append(contentsOf: $0) }
            number += 1
            guard let element = fromToken(token as CFData)?.takeRetainedValue(),
                  element.value(kAXRoleAttribute, as: String.self) == kAXWindowRole,
                  let id = id(element), missing.remove(id) != nil else { continue }
            found.append(element)
        }
        return found
    }
}

/// Unread counts, read from the icons in Apple's Dock: apps give them to nobody else.
enum Badges {
    /// App path → badge. Off the main thread, so a slow answer never delays the dock.
    @concurrent static func read() async -> [String: String] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var badges: [String: String] = [:]
        for list in app.value(kAXChildrenAttribute, as: [AXUIElement].self) ?? [] {
            for item in list.value(kAXChildrenAttribute, as: [AXUIElement].self) ?? [] {
                guard let badge = item.value("AXStatusLabel", as: String.self), !badge.isEmpty,
                      let url = item.value(kAXURLAttribute, as: URL.self) else { continue }
                badges[url.path] = badge
            }
        }
        return badges
    }
}
