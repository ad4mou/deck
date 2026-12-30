import AppKit

/// Which desktops (Spaces) an app's windows open on.
enum DesktopChoice: Equatable, Sendable, Codable {
    case all
    /// A desktop's ID, which stays the same across restarts.
    case one(String)
    /// Wherever you are. Stored only to override Apple's Dock.
    case none

    init(from decoder: Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }

    init(_ text: String) {
        switch text {
        case "all": self = .all
        case "none": self = .none
        default: self = .one(text)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .all: try c.encode("all")
        case .none: try c.encode("none")
        case .one(let id): try c.encode(id)
        }
    }
}

/// Puts apps on desktops. macOS has no public way to do this, so it uses the
/// window server functions Apple's Dock uses. They need no permission, and
/// Apple's own settings are read but never written. If a macOS update removes
/// the functions, `isAvailable` turns false and the menu leaves the choice out.
@MainActor
enum Desktops {
    struct Desktop: Equatable { let number: Int; let id: String; let space: UInt64 }

    private typealias Connection = @convention(c) () -> Int32
    private typealias Active = @convention(c) (Int32) -> UInt64
    private typealias List = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias OfWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias AssignAll = @convention(c) (Int32, pid_t) -> Int32
    private typealias AssignOne = @convention(c) (Int32, pid_t, UInt64) -> Int32

    private struct API {
        let connection: Int32
        let active: Active, list: List, ofWindows: OfWindows, assignAll: AssignAll, assignOne: AssignOne
    }

    private static let api: API? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let connection = dlsym(lib, "SLSMainConnectionID"), let active = dlsym(lib, "SLSGetActiveSpace"),
              let list = dlsym(lib, "SLSCopyManagedDisplaySpaces"), let ofWindows = dlsym(lib, "SLSCopySpacesForWindows"),
              let all = dlsym(lib, "SLSProcessAssignToAllSpaces"), let one = dlsym(lib, "SLSProcessAssignToSpace")
        else { return nil }
        return API(connection: unsafeBitCast(connection, to: Connection.self)(),
                   active: unsafeBitCast(active, to: Active.self), list: unsafeBitCast(list, to: List.self),
                   ofWindows: unsafeBitCast(ofWindows, to: OfWindows.self),
                   assignAll: unsafeBitCast(all, to: AssignAll.self), assignOne: unsafeBitCast(one, to: AssignOne.self))
    }()

    static var isAvailable: Bool { api != nil }

    /// The ordinary desktops, numbered as in Mission Control. Full screen ones aren't included.
    static var all: [Desktop] {
        guard let api, let displays = api.list(api.connection)?.takeRetainedValue() as? [[String: Any]] else { return [] }
        let spaces = displays.flatMap { $0["Spaces"] as? [[String: Any]] ?? [] }.filter { $0["type"] as? Int == 0 }
        return spaces.enumerated().compactMap { i, space in
            guard let id = space["uuid"] as? String, let number = space["ManagedSpaceID"] as? UInt64 else { return nil }
            return Desktop(number: i + 1, id: id, space: number)
        }
    }

    /// nil in a full screen app.
    static var current: Desktop? {
        guard let api else { return nil }
        let active = api.active(api.connection)
        return all.first { $0.space == active }
    }

    /// Whether a window is on any desktop. Apps keep hidden helper windows that aren't.
    static func hasDesktop(window: CGWindowID) -> Bool {
        guard let api else { return true }
        return ((api.ofWindows(api.connection, 7, [window] as CFArray)?.takeRetainedValue() as? [Any])?.isEmpty ?? true) == false
    }

    /// What Apple's Dock has set for an app.
    static func applesChoice(for bundleID: String) -> DesktopChoice {
        let domain = "com.apple.spaces" as CFString
        CFPreferencesAppSynchronize(domain)
        let bindings = CFPreferencesCopyAppValue("app-bindings" as CFString, domain) as? [String: String]
        guard let value = bindings?[bundleID.lowercased()] else { return .none }
        return value == "AllSpaces" ? .all : .one(value)
    }

    static func assign(_ pid: pid_t, to choice: DesktopChoice) {
        guard let api else { return }
        switch choice {
        case .all: _ = api.assignAll(api.connection, pid)
        case .one(let id):
            // The desktop may have been closed since.
            guard let desktop = all.first(where: { $0.id == id }) else { return }
            _ = api.assignOne(api.connection, pid, desktop.space)
        case .none: _ = api.assignOne(api.connection, pid, 0)
        }
    }

    /// Lets go of an app: its windows stay where they are, or here if they were everywhere.
    static func release(_ pid: pid_t, wasEverywhere: Bool) {
        if wasEverywhere, let current { assign(pid, to: .one(current.id)) }
        assign(pid, to: .none)
    }
}
