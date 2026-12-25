import Foundation

/// One thing pinned to the dock. A type plus its data, so folders, websites,
/// widgets… can be added later without changing how the dock stores things.
///
/// In JSON: `{ "type": "app", "bundleID": "com.apple.finder" }`.
enum DockItem: Hashable, Identifiable, Sendable {
    case app(AppItem)
    case trash
    /// A type this version doesn't know (from a newer Deck). Not shown, but
    /// written back untouched so nothing is lost.
    case unknown(JSONValue)

    struct AppItem: Hashable, Codable, Sendable {
        var bundleID: String
        /// Where the app was when pinned. Only a hint, for when several copies exist.
        var path: String?
    }

    var id: String {
        switch self {
        case .app(let app): Self.appID(app.bundleID)
        case .trash: "trash"
        case .unknown(let raw): "unknown:\(raw.hashValue)"
        }
    }

    static func appID(_ bundleID: String) -> String { "app:" + bundleID }

    static func app(_ bundleID: String) -> DockItem { .app(AppItem(bundleID: bundleID)) }

    var bundleID: String? {
        if case .app(let app) = self { app.bundleID } else { nil }
    }
}

extension DockItem: Codable {
    private enum CodingKeys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let type = try? decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .type)
        switch type {
        case "app":
            if let app = try? AppItem(from: decoder) { self = .app(app); return }
        case "trash":
            self = .trash; return
        default: break
        }
        self = .unknown(try JSONValue(from: decoder))
    }

    func encode(to encoder: Encoder) throws {
        if case .unknown(let raw) = self { return try raw.encode(to: encoder) }
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .app(let app):
            try c.encode("app", forKey: .type)
            try app.encode(to: encoder)
        case .trash:
            try c.encode("trash", forKey: .type)
        case .unknown: break
        }
    }
}

/// Any JSON, kept as is.
enum JSONValue: Hashable, Codable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}
