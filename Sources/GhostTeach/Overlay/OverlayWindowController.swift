import AppKit
import SwiftUI

// ─────────────────────────────────────────────
// Overlay Window Controller
// Manages the invisible floating panel, ghost mode,
// and dynamic resizing between full HUD & collapsed pill.
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@MainActor
class OverlayWindowController {

    private var panel: NSPanel!
    private var isVisible = true
    private let viewModel = OverlayViewModel()

    /// Creates the floating overlay window
    func createOverlay() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let overlayWidth: CGFloat = 700
        let overlayHeight: CGFloat = 350
        let origin = NSPoint(
            x: screenFrame.midX - (overlayWidth / 2.0),
            y: screenFrame.midY - (overlayHeight / 2.0)
        )

        panel = NSPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: overlayWidth, height: overlayHeight)),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.minSize = NSSize(width: overlayWidth, height: overlayHeight)
        panel.maxSize = NSSize(width: overlayWidth, height: overlayHeight)
        panel.center()

        // ══════════════════════════════════════════════
        // 🔑 INVISIBLE TO SCREEN SHARING (GHOST MODE)
        // ══════════════════════════════════════════════
        panel.sharingType = .none

        panel.level = .floating
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary
        ]

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true

        // Dynamic resizing callback
        viewModel.onResizeWindow = { [weak self] width, height in
            self?.resizeWindow(width: width, height: height)
        }

        viewModel.onToggleGhostMode = { [weak self] enabled in
            self?.setGhostMode(enabled)
        }

        viewModel.onFocusWindow = { [weak self] in
            self?.focusWindow()
        }

        let hostingView = NSHostingView(rootView: TeachingOverlayView(viewModel: viewModel))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 16
        hostingView.layer?.masksToBounds = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.invalidateShadow()

        panel.orderFrontRegardless()
    }

    /// Resize window smoothly (e.g. collapsed pill vs full view), keeping it centered
    func resizeWindow(width: CGFloat, height: CGFloat) {
        guard let panel = panel else { return }
        let currentFrame = panel.frame
        let newOrigin = NSPoint(
            x: currentFrame.midX - (width / 2.0),
            y: currentFrame.midY - (height / 2.0)
        )
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: width, height: height))
        panel.setFrame(newFrame, display: true, animate: true)
        panel.contentView?.layer?.cornerRadius = viewModel.isCollapsed ? (height / 2.0) : 16
        panel.invalidateShadow()
    }

    /// Toggle overlay visibility (re-centers whenever it opens)
    func toggle() {
        if isVisible {
            hideOverlay()
        } else {
            showOverlay()
        }
    }

    /// Explicitly show and bring overlay to front
    func showOverlay() {
        panel.center()
        panel.orderFrontRegardless()
        isVisible = true
    }

    /// Explicitly hide overlay
    func hideOverlay() {
        panel.orderOut(nil)
        isVisible = false
    }

    /// Bring window to the front and make it key for typing focus
    func focusWindow() {
        guard let panel = panel else { return }
        if !isVisible {
            toggle()
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Toggle Ghost Mode (invisibility to screenshots and screen shares)
    func setGhostMode(_ enabled: Bool) {
        panel.sharingType = enabled ? .none : .readOnly
        viewModel.isGhostMode = enabled
    }

    /// Set overlay opacity
    func setOpacity(_ value: Double) {
        panel.alphaValue = CGFloat(value)
    }

    var model: OverlayViewModel {
        return viewModel
    }
}
