import CoreGraphics
import Foundation
import Testing
@testable import Deck

private func decode(_ json: String) throws -> DeckSettings {
    try JSONDecoder().decode(DeckSettings.self, from: Data(json.utf8))
}

@Suite struct SettingsTests {
    @Test func oldOrDamagedFieldsKeepDefaults() throws {
        let s = try decode(#"{ "iconSize": 40, "visibility": "someday", "spacing": "wide", "theme": { "tint": 9 } }"#)
        #expect(s.iconSize == 40)
        #expect(s.visibility == .edge)
        #expect(s.spacing == DeckSettings().spacing)
        #expect(s.theme.tint == 1)
        #expect(s.neverShow.isEmpty)
    }

    @Test func roundTrip() throws {
        var s = DeckSettings()
        s.items = [.app("com.example.a"), .trash]
        s.hideShortcut.combo = nil
        s.isStowed = true
        let back = try JSONDecoder().decode(DeckSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        #expect(back.hideShortcut.combo == nil) // a removed shortcut stays removed
    }

    @Test func unknownItemsSurvive() throws {
        let s = try decode(#"{ "items": [{ "type": "app", "bundleID": "com.example.a" }, { "type": "url", "url": "example://x", "n": 2 }] }"#)
        #expect(s.items.count == 2)
        let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        #expect(json.contains("example:"))
        #expect(json.contains(#""type":"url""#))
    }

    @Test func duplicatesAreDropped() throws {
        let s = try decode(#"{ "items": [{ "type": "trash" }, { "type": "trash" }] }"#)
        #expect(s.items == [.trash])
    }

    @Test func brokenFileIsKept() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(url: dir.appending(path: "settings.json"))
        try Data("{ oops".utf8).write(to: store.url)
        #expect(store.load() == DeckSettings())
        #expect(try String(contentsOf: dir.appending(path: "settings.broken.json"), encoding: .utf8) == "{ oops")
    }

    @Test func pinning() {
        var s = DeckSettings()
        s.items = [.app("a"), .app("b"), .app("c"), .trash]
        s.pin(.app("d"))
        #expect(s.items.map(\.id) == ["app:a", "app:b", "app:c", "app:d", "trash"])
        s.pin(.app("a"), at: 2) // third among the others
        #expect(s.items.map(\.id) == ["app:b", "app:c", "app:a", "app:d", "trash"])
        s.pin(.app("b"), at: 4)
        #expect(s.items.map(\.id) == ["app:c", "app:a", "app:d", "app:b", "trash"])
    }

    @Test func desktopsAreReadable() throws {
        var s = try decode(#"{ "desktops": { "a": "all", "b": "none", "c": "1234-ABCD" }, "iconSize": 40 }"#)
        #expect(s.desktops == ["a": .all, "b": .none, "c": .one("1234-ABCD")])
        #expect(try JSONDecoder().decode(DeckSettings.self, from: JSONEncoder().encode(s)) == s)
        s = try decode(#"{ "desktops": 3, "iconSize": 40 }"#)
        #expect(s.desktops.isEmpty && s.iconSize == 40)
    }

    @Test func trashStaysLast() throws {
        var s = try decode(#"{ "items": [{ "type": "trash" }, { "type": "app", "bundleID": "a" }] }"#)
        #expect(s.items == [.app("a"), .trash])
        s.items.append(.app("b"))
        #expect(s.items == [.app("a"), .app("b"), .trash])
        s.unpin("trash") // still removable
        #expect(s.items == [.app("a"), .app("b")])
    }

    @Test func pinningSkipsItemsThatArentOnScreen() {
        var s = DeckSettings()
        s.items = [.app("missing"), .app("a"), .app("b")]
        s.pin(.app("b"), at: 0, among: ["app:a", "app:b"])
        #expect(s.items.map(\.id) == ["app:missing", "app:b", "app:a"])
    }

    @Test func neverShowAndPinAreExclusive() {
        var s = DeckSettings()
        s.items = [.app("a")]
        s.neverShow("a")
        #expect(s.items.isEmpty && s.neverShow.contains("a"))
        s.pin(.app("a"))
        #expect(s.isPinned("app:a") && !s.neverShow.contains("a"))
    }
}

@Suite struct LayoutTests {
    let layout = DockLayout(pinned: 3, open: 2, icon: 34, spacing: 8)

    @Test func clicksMatchDrawing() {
        for i in 0..<layout.count { #expect(layout.index(at: layout.x(i) + 17) == i) }
        #expect(layout.index(at: 0) == 0)
        #expect(layout.index(at: layout.width) == 4)
        #expect(layout.index(at: layout.width + 1) == nil)
        #expect(layout.x(4) + 34 + layout.sidePadding == layout.width)
    }

    @Test func dropIndexStaysAmongPinned() {
        #expect(layout.dropIndex(at: -50) == 0)
        #expect(layout.dropIndex(at: layout.x(1) + 17) == 1)
        #expect(layout.dropIndex(at: 9999) == 3)
    }

    @Test func backgroundIsClearOfIcons() {
        #expect(layout.isOnBackground(2) && layout.isOnBackground(layout.width - 2) && layout.isOnBackground(layout.separatorX))
        for i in 0..<layout.count {
            #expect(!layout.isOnBackground(layout.x(i)) && !layout.isOnBackground(layout.x(i) + 34))
        }
    }

    @Test func trashComesAfterOpenApps() {
        let l = DockLayout(pinned: 3, open: 2, trash: true, icon: 34, spacing: 8)
        #expect(l.count == 6)
        #expect(l.x(5) + 34 + l.sidePadding == l.width)
        #expect(!DockLayout(pinned: 3, open: 0, trash: true, icon: 34, spacing: 8).hasSeparator)
    }

    @Test func cornersAreClearOfIcons() {
        #expect(layout.corner(x: 4, y: layout.height - 4) == .left)
        #expect(layout.corner(x: layout.width - 4, y: layout.height - 4) == .right)
        #expect(layout.corner(x: 4, y: 4) == nil)
        for i in 0..<layout.count { #expect(layout.corner(x: layout.x(i) + 17, y: layout.height / 2) == nil) }
    }

    @Test func cornerFollowsTheMouse() {
        #expect(layout.scale(draggedOut: layout.width / 2, up: 0) == 2)
        #expect(layout.scale(draggedOut: 0, up: -layout.height / 2) == 0.5)
        #expect(layout.scale(draggedOut: -9999, up: 0) > 0)
    }

    @Test func shrinksToFit() {
        let l = DockLayout(pinned: 60, open: 0, icon: 64, spacing: 24, maxWidth: 1400)
        #expect(l.width <= 1400)
        #expect(DockLayout(pinned: 0, open: 0, icon: 34, spacing: 8).width > 0)
    }
}

@Suite struct VisibilityTests {
    @Test func modes() {
        #expect(VisibilityState(mode: .always).shouldShow)
        #expect(!VisibilityState(mode: .edge).shouldShow)
        #expect(VisibilityState(mode: .edge, isHovering: true).shouldShow)
        #expect(VisibilityState(mode: .uncovered).shouldShow)
        #expect(!VisibilityState(mode: .uncovered, isCovered: true).shouldShow)
        #expect(VisibilityState(mode: .uncovered, isHovering: true, isCovered: true).shouldShow)
        #expect(!VisibilityState(mode: .always, isStowed: true, isHovering: true, isBusy: true).shouldShow)
    }

    @Test func cover() {
        func window(_ layer: Int, pid: Int32 = 1, alpha: Double = 1, y: Double = 0) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowOwnerPID as String: pid, kCGWindowAlpha as String: alpha,
             kCGWindowBounds as String: ["X": 0.0, "Y": y, "Width": 800.0, "Height": 600.0] as NSDictionary]
        }
        let dock = CGRect(x: 300, y: 550, width: 200, height: 50)
        #expect(WindowCover.isCovered(dock, by: [window(0)], ownPID: 9))
        #expect(!WindowCover.isCovered(dock, by: [window(0, y: 600)], ownPID: 9))
        #expect(!WindowCover.isCovered(dock, by: [window(20), window(0, pid: 9), window(0, alpha: 0)], ownPID: 9))
    }
}
