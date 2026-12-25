import AppKit
import Carbon.HIToolbox

/// One system-wide hot key via Carbon's `RegisterEventHotKey`, which works
/// from any app and needs no Accessibility permission.
@MainActor
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private var handlerInstalled = false
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    /// Returns false if macOS refused the combo (usually taken by another app).
    @discardableResult
    func register(_ combo: KeyCombo?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let combo else { return true }
        installHandlerIfNeeded()
        guard let keyCode = combo.carbonKeyCode else { return false }
        let status = RegisterEventHotKey(keyCode, combo.carbonModifiers,
                                         EventHotKeyID(signature: 0x4445_434B /* "DECK" */, id: 1),
                                         GetApplicationEventTarget(), 0, &ref)
        return status == noErr
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}
