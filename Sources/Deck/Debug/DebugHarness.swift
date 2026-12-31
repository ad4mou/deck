#if DEBUG
import AppKit

/// Drives the running app from scripts/debug.swift, so it can be tested without
/// touching the real mouse or keyboard. Debug builds only.
@MainActor
final class DebugHarness {
    private unowned let app: AppDelegate
    private var token: NSObjectProtocol?
    private var fakeMouse: NSPoint?

    init(delegate: AppDelegate) {
        app = delegate
        token = DistributedNotificationCenter.default().addObserver(
            forName: .init("app.deck.debug"), object: nil, queue: .main
        ) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.run(command) }
        }
    }

    private func run(_ command: String) {
        let words = command.split(separator: " ", maxSplits: 2).map(String.init)
        let arg = words.count > 1 ? words[1] : ""
        let dock = app.dock, model = app.model
        // Never fall back to another icon: these are real apps.
        if ["hover", "click", "drag"].contains(words.first) || (words.first == "menu" && arg != "none"), !isShown(arg) {
            try? Data("no such icon: \(arg)".utf8).write(to: URL(filePath: "/tmp/deck-state.json"))
            return
        }
        switch words.first {
        case "hover": move(to: center(arg)); dock.mouseMoved()
        case "point": // x y, relative to the dock's bottom left
            let xy = command.split(separator: " ").compactMap { Double($0) }
            move(to: NSPoint(x: dock.area.minX + xy[0], y: dock.area.minY + xy[1])); dock.mouseMoved()
        case "leave": move(to: NSPoint(x: dock.area.midX, y: dock.area.maxY + 200)); dock.mouseLeft()
        case "realmouse": fakeMouse = nil; dock.mouse = { NSEvent.mouseLocation }
        case "click": move(to: center(arg)); dock.mouseMoved(); send(.leftMouseDown); send(.leftMouseUp)
        case "drag": // id targetIndex|out
            move(to: center(arg)); dock.mouseMoved(); send(.leftMouseDown)
            let a = dock.area
            let layout = model.layout
            move(to: words[2] == "out" ? NSPoint(x: a.midX, y: a.maxY + 150)
                 : NSPoint(x: a.minX + layout.x(Int(words[2])!) + layout.icon / 2, y: a.midY))
            send(.leftMouseDragged)
        case "corner": move(to: NSPoint(x: dock.area.maxX - 6, y: dock.area.maxY - 6)); dock.mouseMoved()
        case "resize": // dx dy, after "corner"; then "release"
            let d = command.split(separator: " ").compactMap { Double($0) }
            let p = fakeMouse ?? .zero
            send(.leftMouseDown)
            for i in 1...10 { move(to: NSPoint(x: p.x + d[0] * Double(i) / 10, y: p.y + d[1] * Double(i) / 10)); send(.leftMouseDragged) }
        case "release": send(.leftMouseUp)
        case "dropin": // path index: an app dragged from Finder
            let xy = command.split(separator: " ").last.flatMap { Int($0) } ?? 0
            let path = command.dropFirst(7).split(separator: " ").dropLast().joined(separator: " ")
            move(to: NSPoint(x: dock.area.minX + model.layout.x(xy) + 5, y: dock.area.midY))
            _ = dock.filesDragged([URL(filePath: path)])
            _ = dock.filesDropped([URL(filePath: path)])
        case "menu": move(to: arg == "none" ? .init(x: dock.area.minX + 1, y: dock.area.minY + 1) : center(arg)); dock.mouseMoved()
            // Not from this block: an open menu would hold up the next command.
            Timer.scheduledTimer(withTimeInterval: 0, repeats: false) { _ in MainActor.assumeIsolated { dock.contextMenuRequested() } }
        case "choose": // pick from the open menu by title
            let title = command.dropFirst(7)
            // "Options/All Desktops" picks from a submenu.
            var menu = dock.menu
            let path = title.split(separator: "/")
            for name in path.dropLast() { menu = menu?.items.first { $0.title == name }?.submenu }
            guard let menu, let last = path.last, let i = menu.items.firstIndex(where: { $0.title.hasPrefix(last) }) else { return }
            dock.menu?.cancelTrackingWithoutAnimation()
            menu.performActionForItem(at: i)
        case "badge": // bundleID text
            if let entry = model.shown.first(where: { $0.id == "app:" + arg }) { model.fakeBadge(words[2], on: entry) }
        case "openfile": // bundleID path: a file dropped on an app
            guard isShown(arg) else { return }
            move(to: center(arg))
            let files = [URL(filePath: words[2])]
            if dock.filesDragged(files) != [] { _ = dock.filesDropped(files) } else { dock.filesDragLeft() }
        case "closemenu": dock.menu?.cancelTrackingWithoutAnimation()
        case "welcome": // close | x y (a click, from the window's top left)
            guard let window = app.welcome.window else { return }
            let xy = command.split(separator: " ").compactMap { Double($0) }
            guard xy.count == 2 else { window.performClose(nil); break }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSEvent.mouseEvent(with: type, location: NSPoint(x: xy[0], y: window.frame.height - xy[1]), modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map(window.sendEvent)
            }
        case "quit": Timer.scheduledTimer(withTimeInterval: 0, repeats: false) { _ in MainActor.assumeIsolated { NSApp.terminate(nil) } }
        case "toggle": dock.toggleStowed()
        case "settings": if let tab = SettingsView.Tab(rawValue: arg) { app.settingsWindow.state.tab = tab }; app.settingsWindow.show()
        case "peeksettings": // behind everything, without taking focus
            if let tab = SettingsView.Tab(rawValue: arg) { app.settingsWindow.state.tab = tab }
            app.settingsWindow.showBehind()
        case "set": // merge JSON into the settings
            var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(model.settings)) as! [String: Any]
            let patch = try! JSONSerialization.jsonObject(with: Data(command.dropFirst(4).utf8)) as! [String: Any]
            json.merge(patch) { $1 }
            model.settings = try! JSONDecoder().decode(DeckSettings.self, from: JSONSerialization.data(withJSONObject: json))
        default: break
        }
        writeState()
    }

    private func move(to p: NSPoint) { fakeMouse = p; app.dock.mouse = { p } }

    private func isShown(_ id: String) -> Bool { app.model.shown.contains { $0.id == id || $0.id == "app:" + id } }

    private func center(_ id: String) -> NSPoint {
        let layout = app.model.layout, a = app.dock.area
        let i = app.model.shown.firstIndex { $0.id == id || $0.id == "app:" + id } ?? 0
        return NSPoint(x: a.minX + layout.x(i) + layout.icon / 2, y: a.midY)
    }

    /// Goes through the window like a real event would.
    private func send(_ type: NSEvent.EventType) {
        let p = fakeMouse ?? NSEvent.mouseLocation, f = app.dock.panelFrame
        guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x - f.minX, y: p.y - f.minY), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.dock.panelNumber,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        app.dock.send(event)
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.flatMap { item in
            let mark = item.state == .on ? "✓ " : item.state == .mixed ? "◆ " : ""
            return [mark + item.title + (item.isAlternate ? " (⌥)" : "")] + (item.submenu.map(titles) ?? []).map { "  " + $0 }
        }
    }

    private func writeState() {
        let dock = app.dock, model = app.model, a = dock.area
        let state: [String: Any] = [
            "shown": dock.isShown, "area": [a.minX, a.minY, a.width, a.height],
            "pinned": model.pinned.map { "\($0.id)\($0.isRunning ? "*" : "")" }, "open": model.open.map(\.id),
            "drawn": model.shown.map(\.id), "removes": model.dragRemoves,
            "front": model.frontID ?? "", "hovered": model.hoveredID ?? "", "covered": dock.state.isCovered,
            "stowed": dock.state.isStowed, "hovering": dock.state.isHovering, "busy": dock.state.isBusy,
            "deckActive": NSApp.isActive, "keyWindow": NSApp.keyWindow?.title ?? "none",
            "menu": dock.menu.map(titles) ?? [], "badges": model.badges, "accessibility": Accessibility.isAllowed,
            "welcome": app.welcome.window?.isVisible ?? false, "dockSwitch": model.settings.hidesAppleDock,
            "shortcutRefused": app.settingsWindow.state.shortcutRefused,
        ]
        let data = try! JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try! data.write(to: URL(filePath: "/tmp/deck-state.json"))
    }
}
#endif
