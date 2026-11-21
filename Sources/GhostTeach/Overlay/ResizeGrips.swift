import AppKit
import SwiftUI

// ─────────────────────────────────────────────
// Corner resize grips
//
// ISSUE:  The overlay could not be stretched. Dragging its corners did nothing,
//         so its size was effectively fixed.
// CAUSE:  1) The panel is borderless, so the system's own resize edge is only
//            ~1 pt wide and almost impossible to grab.
//         2) The panel's corners are rounded and the window is see-through; macOS
//            sends clicks on fully transparent pixels to the app BEHIND the window,
//            so the exact corner pixels could never receive the drag.
//         3) In the compact layout the window's real corners are empty space next to
//            the control bar, not the visible panel.
// FIX:    Four invisible 22×22 pt grips sit just inside each visible corner of the
//         panel (overlaid in SwiftUI on GlassAnswerPanel and MainPanel). Dragging one
//         resizes the window from that corner while the opposite corner stays put,
//         clamped to the window's minSize and the screen.
// APPROACH:
//         - An AppKit NSView (not a SwiftUI gesture) so it can say
//           mouseDownCanMoveWindow = false; otherwise isMovableByWindowBackground
//           would move the window instead of resizing it.
//         - It fills itself with 1% white: invisible, but not fully transparent, so
//           macOS delivers the click to us instead of the app behind.
//         - No visible mark (removed on request); the diagonal resize cursor appears
//           on hover so the corner is still discoverable.
//         - The mouse position comes from NSEvent.mouseLocation (screen coordinates),
//           because the window itself moves while dragging a left/top corner.
//         - On mouse-up it posts didEndLiveResize so OverlayWindowController saves the
//           new size, and the overlay reopens at that size next time.
// ─────────────────────────────────────────────

enum ResizeCorner { case topLeft, topRight, bottomLeft, bottomRight }

final class ResizeGripView: NSView {
    let corner: ResizeCorner
    private var startFrame: NSRect = .zero
    private var startMouse: NSPoint = .zero

    init(corner: ResizeCorner) {
        self.corner = corner
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    // Dragging a grip must resize, not move the window (the panel is movable by its background)
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition = switch corner {
                case .topLeft: .topLeft; case .topRight: .topRight
                case .bottomLeft: .bottomLeft; case .bottomRight: .bottomRight }
            return NSCursor.frameResize(position: pos, directions: .all)
        }
        return .crosshair
    }
    override func cursorUpdate(with event: NSEvent) { cursor.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

    override func draw(_ dirtyRect: NSRect) {
        // Nothing visible: an almost invisible fill only keeps the corner clickable on a
        // see-through window. The resize cursor shows when the mouse is over a corner.
        NSColor.white.withAlphaComponent(0.01).setFill()
        bounds.fill()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        startFrame = window.frame
        startMouse = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let m = NSEvent.mouseLocation
        let dx = m.x - startMouse.x, dy = m.y - startMouse.y
        let minS = window.minSize, maxS = window.maxSize
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        let leftEdge = corner == .topLeft || corner == .bottomLeft
        let bottomEdge = corner == .bottomLeft || corner == .bottomRight

        var w = startFrame.width + (leftEdge ? -dx : dx)
        var h = startFrame.height + (bottomEdge ? -dy : dy)
        w = min(max(w, minS.width), min(maxS.width, screen.width))
        h = min(max(h, minS.height), min(maxS.height, screen.height))
        // The opposite corner stays where it was
        let x = leftEdge ? startFrame.maxX - w : startFrame.minX
        let y = bottomEdge ? startFrame.maxY - h : startFrame.minY
        window.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard let window else { return }
        window.invalidateShadow()
        // Lets the window controller save the new size
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
    }
}

private struct ResizeGrip: NSViewRepresentable {
    let corner: ResizeCorner
    func makeNSView(context: Context) -> ResizeGripView { ResizeGripView(corner: corner) }
    func updateNSView(_ nsView: ResizeGripView, context: Context) {}
}

/// Four corner grips, laid over a panel
struct ResizeCorners: View {
    var size: CGFloat = 22
    var body: some View {
        ZStack {
            ResizeGrip(corner: .topLeft).frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ResizeGrip(corner: .topRight).frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            ResizeGrip(corner: .bottomLeft).frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            ResizeGrip(corner: .bottomRight).frame(width: size, height: size).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .allowsHitTesting(true)
    }
}
