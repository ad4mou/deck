import AppKit
import SwiftUI

/// A borderless window that never takes the keyboard and never activates Deck.
final class PassivePanel: NSPanel {
    init(level offset: Int = 0, clickThrough: Bool = false) {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        // Just above Apple's Dock, so ours still works if both are on screen.
        level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1 + offset)
        // Every Space, except the full screen ones.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none // appears and disappears at once
        if clickThrough { ignoresMouseEvents = true }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Stay where we're put, even over the screen edge.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// What the dock's windows report. Points are in screen coordinates.
@MainActor
protocol DockEventHandler: AnyObject {
    func mouseMoved()
    func mouseLeft()
    func mousePressed()
    func mouseDragged()
    func mouseReleased()
    func contextMenuRequested()
    func filesDragged(_ urls: [URL]) -> NSDragOperation
    func filesDragLeft()
    func filesDropped(_ urls: [URL]) -> Bool
}

/// Receives the mouse for the dock, and files dragged onto it.
class DockEventView: NSView {
    weak var handler: DockEventHandler?

    init(content: NSView? = nil) {
        super.init(frame: .zero)
        if let content {
            content.autoresizingMask = [.width, .height]
            addSubview(content)
        }
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { handler?.mouseMoved() }
    override func mouseMoved(with event: NSEvent) { handler?.mouseMoved() }
    override func mouseExited(with event: NSEvent) { handler?.mouseLeft() }
    override func mouseDown(with event: NSEvent) {
        event.modifierFlags.contains(.control) ? handler?.contextMenuRequested() : handler?.mousePressed()
    }
    override func mouseDragged(with event: NSEvent) { handler?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { handler?.mouseReleased() }
    override func rightMouseDown(with event: NSEvent) { handler?.contextMenuRequested() }

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { handler?.filesDragged(urls(info)) ?? [] }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { handler?.filesDragged(urls(info)) ?? [] }
    override func draggingExited(_ info: NSDraggingInfo?) { handler?.filesDragLeft() }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { handler?.filesDropped(urls(info)) ?? false }
}
