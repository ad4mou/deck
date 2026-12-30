import AppKit
import SwiftUI

/// Owns the dock's windows: where they are, when they show, and what the mouse does.
@MainActor
final class DockController: DockEventHandler {
    let model: DockModel
    var openSettings: (() -> Void)?

    private(set) var state = VisibilityState()
    private let panel = PassivePanel()
    /// A thin invisible strip on the screen edge that notices the mouse. Costs
    /// nothing while waiting, unlike watching every mouse move.
    private let strip = PassivePanel(level: -1)
    private let label = PassivePanel(level: 1, clickThrough: true)
    private let ghost = PassivePanel(level: 2, clickThrough: true)
    private let ghostImage = NSImageView()
    private var labelHost: NSHostingView<NameLabel>?

    private var moveMonitors: [Any] = []
    private var coverTimer: Timer?
    private var coverMonitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var badgeTask: Task<Void, Never>?
    private var openable: (urls: [URL], app: URL, answer: Bool)?
    private var peekTask: Task<Void, Never>?
    private var shrinkTask: Task<Void, Never>?
    private var press: (entry: DockEntry, at: NSPoint)?
    private var resize: (layout: DockLayout, corner: DockLayout.Corner, at: NSPoint)?
    /// Where the mouse is. Replaced in debug builds to test without moving the real one.
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    private(set) var menu: NSMenu?

    private static let stripHeight: CGFloat = 3

    init(model: DockModel) {
        self.model = model
        let host = NSHostingView(rootView: DockView(model: model))
        host.sizingOptions = []
        for (window, view) in [(panel, DockEventView(content: host)), (strip, DockEventView())] {
            view.handler = self
            window.contentView = view
        }
        // Fully transparent pixels don't get the mouse; these nearly are.
        strip.backgroundColor = NSColor.black.withAlphaComponent(0.01)
        ghostImage.imageScaling = .scaleProportionallyUpOrDown
        ghost.contentView = ghostImage
        ghost.alphaValue = 0.9
    }

    func start() {
        model.onLayoutChange = { [weak self] in self?.place() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkCover(); self?.refreshTrashIfVisible() }
            })
        }
        // Resolution, displays, or Apple's Dock appearing and disappearing.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.place(); self?.checkCover() } })
        settingsChanged()
    }

    func settingsChanged() {
        state.mode = model.settings.visibility
        state.isStowed = model.settings.isStowed
        for window in [panel, label] { window.appearance = model.settings.theme.nsAppearance }
        place()
        updateCoverWatch()
        apply()
    }

    // MARK: Position

    private var screen: NSScreen? { NSScreen.screens.first }

    /// The dock and the gap under it, on screen.
    var area: NSRect {
        guard let screen else { return .zero }
        let layout = model.layout
        // If Apple's Dock is on screen, sit on top of it.
        let applesDock = screen.visibleFrame.minY - screen.frame.minY
        let base = applesDock > 10 ? screen.visibleFrame.minY : screen.frame.minY
        return NSRect(x: (screen.frame.midX - layout.width / 2).rounded(), y: base,
                      width: layout.width, height: layout.height + DockView.gap)
    }

    private func place() {
        guard let screen else { return }
        if model.screenWidth != screen.frame.width { model.screenWidth = screen.frame.width }
        let area = area
        var frame = NSRect(x: area.minX - DockView.margin, y: area.minY,
                           width: area.width + 2 * DockView.margin, height: area.height + DockView.margin)
        let edge = NSRect(x: area.minX, y: area.minY, width: area.width, height: Self.stripHeight)
        if strip.frame != edge { strip.setFrame(edge, display: false) }

        shrinkTask?.cancel()
        if panel.isVisible, panel.frame.width > frame.width {
            // Getting narrower: keep the room until the animation is done.
            let final = frame
            frame = NSRect(x: panel.frame.minX, y: frame.minY, width: panel.frame.width, height: max(frame.height, panel.frame.height))
            shrinkTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { self?.panel.setFrame(final, display: true) }
            }
        }
        if panel.frame != frame { panel.setFrame(frame, display: panel.isVisible) }
    }

    // MARK: Visibility

    var isShown: Bool { panel.isVisible }

    private func apply() {
        let show = state.shouldShow
        if show != panel.isVisible { show ? reveal() : conceal() }
        let needsStrip = !state.isStowed && state.mode != .always
        if needsStrip != strip.isVisible { needsStrip ? strip.orderFrontRegardless() : strip.orderOut(nil) }
        watchMouse(show && state.isHovering)
        updateBadgeWatch()
    }

    private func reveal() {
        model.refreshTrash()
        place()
        panel.orderFrontRegardless()
        model.isRevealed = true
    }

    /// Gone in the same frame: no fade, no delay.
    private func conceal() {
        panel.orderOut(nil)
        label.orderOut(nil)
        model.hoveredID = nil
        model.pressedID = nil
        model.pointerX = nil
        model.hotCorner = nil
        model.isRevealed = false
    }

    /// macOS doesn't announce badges. Look when the dock appears and every few
    /// seconds while it's on screen; never while it's hidden.
    private func updateBadgeWatch() {
        let on = panel.isVisible && model.settings.showBadges && Accessibility.isAllowed
        if on, badgeTask == nil {
            badgeTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.model.refreshBadges()
                    try? await Task.sleep(for: .seconds(4), tolerance: .seconds(1))
                }
            }
        } else if !on, badgeTask != nil {
            badgeTask?.cancel()
            badgeTask = nil
            if !model.settings.showBadges { Task { await model.refreshBadges() } }
        }
    }

    private func refreshTrashIfVisible() { if panel.isVisible { model.refreshTrash() } }

    /// While the mouse is on the dock, watch it leave. The view's own exit event
    /// can be missed when the dock appears under a fast-moving mouse.
    private func watchMouse(_ on: Bool) {
        if on, moveMonitors.isEmpty {
            let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                MainActor.assumeIsolated { self?.endHoverIfOutside() }
            }
            let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                MainActor.assumeIsolated { self?.endHoverIfOutside() }
                return event
            }
            moveMonitors = [global, local].compactMap { $0 }
        } else if !on, !moveMonitors.isEmpty {
            moveMonitors.forEach(NSEvent.removeMonitor)
            moveMonitors = []
        }
    }

    /// The shortcut: away until pressed again.
    func toggleStowed() {
        peekTask?.cancel()
        let stow = !model.settings.isStowed
        state.isPeeking = !stow
        if stow { state.isHovering = false }
        model.settings.isStowed = stow // → settingsChanged()
        guard !stow else { return }
        peekTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.state.isPeeking = false
            self?.apply()
        }
    }

    // MARK: Covered by a window

    /// macOS doesn't announce other apps' window moves without Accessibility
    /// permission. So, in this mode only: look when something happens (app
    /// switch, Space change, mouse up) and once a second for the rest.
    private func updateCoverWatch() {
        let on = state.mode == .uncovered && !state.isStowed
        if on, coverTimer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkCover() }
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            coverTimer = timer
            coverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkCover() }
            }
            checkCover()
        } else if !on, coverTimer != nil {
            coverTimer?.invalidate()
            coverTimer = nil
            if let coverMonitor { NSEvent.removeMonitor(coverMonitor) }
            coverMonitor = nil
        }
    }

    private func checkCover() {
        guard coverTimer != nil, let screen else { return }
        var rect = area
        rect.origin.y = screen.frame.maxY - rect.maxY // CGWindow counts from the top
        let covered = WindowCover.isCovered(rect)
        guard covered != state.isCovered else { return }
        state.isCovered = covered
        apply()
    }

    // MARK: Mouse

    private func isInside(_ p: NSPoint) -> Bool {
        let a = area
        return p.x >= a.minX && p.x <= a.maxX && p.y >= a.minY - 1 && p.y <= a.maxY
    }

    private func entry(at p: NSPoint) -> DockEntry? {
        guard isInside(p), let i = model.layout.index(at: p.x - area.minX) else { return nil }
        let shown = model.shown
        return shown.indices.contains(i) ? shown[i] : nil
    }

    func mouseMoved() {
        guard isInside(mouse()), !state.isStowed else { return mouseLeft() }
        if !state.isHovering { state.isHovering = true; apply() }
        model.pointerX = mouse().x - area.minX
        let corner = corner(at: mouse())
        if model.hotCorner != corner { model.hotCorner = corner }
        guard corner == nil else {
            model.hoveredID = nil
            if !state.isBusy {
                showLabel("Drag to resize", x: corner == .left ? area.minX + 20 : area.maxX - 20, y: area.maxY)
            }
            return
        }
        hover(entry(at: mouse()))
        if model.hoveredID == nil { label.orderOut(nil) }
    }

    private func corner(at p: NSPoint) -> DockLayout.Corner? {
        model.layout.corner(x: p.x - area.minX, y: p.y - area.minY - DockView.gap)
    }

    func mouseLeft() { endHoverIfOutside() }

    private func endHoverIfOutside() {
        guard !isInside(mouse()) else { return }
        guard resize == nil else { return }
        if model.hoveredID != nil { hover(nil) }
        if model.hotCorner != nil { model.hotCorner = nil; label.orderOut(nil) }
        if model.pointerX != nil { model.pointerX = nil }
        guard state.isHovering else { return }
        state.isHovering = false
        apply()
    }

    private func hover(_ entry: DockEntry?) {
        guard model.hoveredID != entry?.id || (entry != nil && !label.isVisible) else { return }
        model.hoveredID = entry?.id
        guard let entry, model.drag == nil, !state.isBusy, let i = model.shown.firstIndex(where: { $0.id == entry.id }) else {
            return label.orderOut(nil)
        }
        showLabel(entry.name, x: area.minX + model.layout.x(i) + model.layout.icon / 2, y: area.maxY)
    }

    private func showLabel(_ text: String, x: CGFloat, y: CGFloat) {
        let view = NameLabel(text: text, theme: model.settings.theme)
        if let labelHost { labelHost.rootView = view } else {
            labelHost = NSHostingView(rootView: view)
            label.contentView = labelHost
        }
        let size = labelHost?.fittingSize ?? .zero
        label.setFrame(NSRect(x: (x - size.width / 2).rounded(), y: y, width: size.width, height: size.height), display: true)
        label.orderFrontRegardless()
    }

    func mousePressed() {
        if let corner = corner(at: mouse()) {
            resize = (model.layout, corner, mouse())
            model.isResizing = true
            state.isBusy = true
            label.orderOut(nil)
            return
        }
        guard let entry = entry(at: mouse()) else { return }
        press = (entry, mouse())
        model.pressedID = entry.id
    }

    func mouseDragged() {
        if let resize {
            let p = mouse()
            let out = resize.corner == .right ? p.x - resize.at.x : resize.at.x - p.x
            model.resize(from: resize.layout, by: resize.layout.scale(draggedOut: out, up: p.y - resize.at.y))
            return
        }
        guard let press, press.entry.item != .trash else { return } // the Trash stays put
        let p = mouse()
        if model.drag == nil {
            guard hypot(p.x - press.at.x, p.y - press.at.y) > 5 else { return }
            state.isBusy = true
            model.pressedID = nil
            label.orderOut(nil)
            ghostImage.image = press.entry.icon
        }
        updateDrag(press.entry, at: p)
        let size = model.layout.icon * 1.15
        ghost.setFrame(NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), display: true)
        if !ghost.isVisible { ghost.orderFrontRegardless() }
        if model.dragRemoves {
            showLabel("Remove", x: p.x, y: p.y + size / 2)
        } else {
            label.orderOut(nil)
        }
    }

    /// Left of the line pins, right of it unpins. Going by the line as drawn, which
    /// moves over to make room, means the icon never flickers between the two.
    private func updateDrag(_ entry: DockEntry, at p: NSPoint, alwaysPins: Bool = false) {
        let near = p.y < area.maxY + 40 && p.x > area.minX - 40 && p.x < area.maxX + 40
        var target = DockModel.Target.away
        if near {
            let layout = model.layout, x = p.x - area.minX
            let others = model.pinned.filter { $0.id != entry.id }.count
            target = x < layout.separatorX || alwaysPins ? .pinned(min(layout.dropIndex(at: x), others)) : .open
        }
        let drag = DockModel.Drag(entry: entry, target: target)
        guard drag != model.drag else { return }
        model.drag = drag
        place()
    }

    func mouseReleased() {
        if resize != nil {
            resize = nil
            model.isResizing = false
            state.isBusy = false
            endHoverIfOutside()
            return apply()
        }
        defer { press = nil }
        model.pressedID = nil
        if let drag = model.drag {
            finishDrag { self.model.commit(drag) }
        } else if let press, entry(at: mouse())?.id == press.entry.id {
            model.click(press.entry, modifiers: NSEvent.modifierFlags)
        }
    }

    private func finishDrag(_ commit: () -> Void) {
        ghost.orderOut(nil)
        label.orderOut(nil)
        commit()
        model.drag = nil
        state.isBusy = false
        place()
        endHoverIfOutside()
        apply()
    }

    // MARK: Files from Finder

    /// Apps get pinned where they're dropped; other files open in the app they're
    /// dropped on, or go in the Trash.
    func filesDragged(_ urls: [URL]) -> NSDragOperation {
        guard !state.isStowed else { return [] }
        if !state.isHovering { state.isHovering = true; apply() }
        if urls.count == 1, urls[0].pathExtension == "app", let entry = model.entry(forAppAt: urls[0]) {
            state.isBusy = true
            updateDrag(entry, at: mouse(), alwaysPins: true)
            return .generic
        }
        let target = entry(at: mouse())
        hover(target)
        guard !urls.isEmpty, !urls.contains(where: { $0.pathExtension == "app" }), let target else { return [] }
        if target.item == .trash { return .delete }
        return target.url.map { canOpen(urls, with: $0) } == true ? .generic : []
    }

    private func canOpen(_ urls: [URL], with app: URL) -> Bool {
        if let openable, openable.urls == urls, openable.app == app { return openable.answer }
        let answer = urls.allSatisfy { url in
            NSWorkspace.shared.urlsForApplications(toOpen: url).contains { $0.standardizedFileURL.path == app.standardizedFileURL.path }
        }
        openable = (urls, app, answer) // asked again for every mouse move
        return answer
    }

    func filesDragLeft() { finishDrag {} }

    func filesDropped(_ urls: [URL]) -> Bool {
        if var drag = model.drag {
            if drag.target == .away { drag.target = .pinned(model.pinned.count) }
            finishDrag { self.model.commit(drag) }
            return true
        }
        guard let target = entry(at: mouse()) else { return false }
        if let app = target.url {
            guard canOpen(urls, with: app) else { return false }
            Launcher.open(urls, with: app)
            finishDrag {}
            return true
        }
        NSWorkspace.shared.recycle(urls) { [weak self] _, _ in
            Task { @MainActor in self?.model.refreshTrash() }
        }
        return true
    }

    // MARK: Menu

    func contextMenuRequested() {
        let p = mouse()
        // Clicks in the gaps go to the nearest icon, but the ends and the line
        // between the groups are Deck's own: that's where Quit Deck is.
        let entry = model.layout.isOnBackground(p.x - area.minX) ? nil : entry(at: p)
        let menu = DockMenu.make(for: entry, model: model, controller: self)
        state.isBusy = true
        label.orderOut(nil)
        apply()
        self.menu = menu
        // Opens just above the dock, over the icon. Returns when the menu closes.
        var x = p.x
        if let entry, let i = model.shown.firstIndex(where: { $0.id == entry.id }) { x = area.minX + model.layout.x(i) }
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: area.maxY + menu.visibleHeight + 6), in: nil)
        self.menu = nil
        state.isBusy = false
        endHoverIfOutside()
        apply()
    }

    // MARK: For tests

    var panelFrame: NSRect { panel.frame }
    var panelNumber: Int { panel.windowNumber }
    func send(_ event: NSEvent) { panel.sendEvent(event) }
    var eventView: DockEventView? { panel.contentView as? DockEventView }
}
