import AppKit

/// Where Apple's Dock keeps its settings. Replaced in tests.
@MainActor
protocol DockPreferences {
    /// nil if it isn't set.
    func value(_ key: String) -> Any?
    /// nil deletes it.
    func set(_ value: Any?, for key: String)
    /// The Dock only reads its settings when it starts. macOS starts it again by itself.
    func restartDock()
}

/// Hides Apple's Dock by making it wait 1000 seconds before it appears, and puts
/// everything back afterwards. The Dock keeps running: it's also Mission Control.
///
/// The user's own values are saved to a file before anything changes. While that
/// file exists, the change is Deck's to undo, even after a crash. Without it, a
/// hidden Dock is the user's own doing and is left alone.
@MainActor
final class AppleDock {
    static let standard = AppleDock(
        preferences: SystemDockPreferences(),
        savedURL: SettingsStore.standard.url.deletingLastPathComponent().appending(path: "apple-dock.plist"))

    static let autohide = "autohide", delay = "autohide-delay"
    static let hiddenDelay = 1000.0
    private static let keys = [autohide, delay]
    /// Nobody waits this long for a Dock they want to see.
    private static let longDelay = 10.0

    private let preferences: DockPreferences
    private let savedURL: URL

    init(preferences: DockPreferences, savedURL: URL) {
        self.preferences = preferences
        self.savedURL = savedURL
    }

    /// Hidden without Deck's help.
    var isHiddenByUser: Bool { !isHiddenByDeck && isHidden }
    /// Deck changed the Dock and hasn't put it back yet.
    var isHiddenByDeck: Bool { FileManager.default.fileExists(atPath: savedURL.path) }

    private var isHidden: Bool { number(Self.autohide) == 1 && (number(Self.delay) ?? 0) >= Self.longDelay }
    private func number(_ key: String) -> Double? { (preferences.value(key) as? NSNumber)?.doubleValue }

    private func isOurs(_ key: String) -> Bool { number(key) == (key == Self.delay ? Self.hiddenDelay : 1) }

    /// False if the original values couldn't be saved, in which case nothing changed.
    @discardableResult
    func hide() -> Bool {
        let saved = readSaved()
        if isHidden, !(saved != nil && isOurs(Self.delay)) {
            // The user's own values. If Deck had hidden the Dock, they've since taken over.
            forgetSaved()
            return true
        }
        let toChange = Self.keys.filter { !isOurs($0) }
        guard !toChange.isEmpty else { return true } // still hidden, from before a crash or restart

        // A value that is already Deck's, from a run that was cut short, is never an original.
        var originals: [String: Any] = [:]
        for key in Self.keys {
            originals[key] = saved != nil && isOurs(key) ? saved?[key] : preferences.value(key)
        }
        guard save(originals) else { return false }
        for key in toChange { preferences.set(key == Self.delay ? Self.hiddenDelay as Any : true, for: key) }
        preferences.restartDock()
        return true
    }

    /// Puts back what Deck changed. Values the user changed in the meantime stay.
    func restore() {
        guard isHiddenByDeck else { return }
        guard let saved = readSaved() else { return forgetSaved() }
        var changed = false
        for key in Self.keys where isOurs(key) {
            let original = saved[key]
            if let original = original as? NSObject, original.isEqual(preferences.value(key)) { continue }
            preferences.set(original, for: key)
            changed = true
        }
        // Only now: if this is cut short, the next launch can finish it.
        forgetSaved()
        if changed { preferences.restartDock() }
    }

    // MARK: Saved values

    /// A binary property list, because it keeps the exact types and precision. A missing key means "not set".
    private func readSaved() -> [String: Any]? {
        guard let data = try? Data(contentsOf: savedURL) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private func save(_ values: [String: Any]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: savedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: savedURL, options: .atomic)
            return true
        } catch {
            NSLog("Deck: could not save the Dock's settings, so it was left alone: \(error)")
            return false
        }
    }

    private func forgetSaved() { try? FileManager.default.removeItem(at: savedURL) }
}

struct SystemDockPreferences: DockPreferences {
    private var domain: CFString { "com.apple.dock" as CFString }

    func value(_ key: String) -> Any? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    func set(_ value: Any?, for key: String) {
        CFPreferencesSetValue(key as CFString, value as CFPropertyList?, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    func restartDock() {
        for dock in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock") {
            kill(dock.processIdentifier, SIGTERM) // what `killall Dock` does
        }
    }
}
