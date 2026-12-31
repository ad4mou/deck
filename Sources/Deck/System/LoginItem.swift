import ServiceManagement

/// Whether Deck starts at login.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns what went wrong, if anything.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            return "macOS refused: \(error.localizedDescription)"
        }
        return on && SMAppService.mainApp.status == .requiresApproval
            ? "Allow Deck in System Settings → General → Login Items." : nil
    }
}
