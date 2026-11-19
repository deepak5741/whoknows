import AppKit
import SwiftUI

// ─────────────────────────────────────────────
// Overlay Window Controller
// Floating, resizable panel. Small (≥ 380 pt wide) shows one
// column; stretching past 720 pt shows the question sidebar.
// Collapses to a pill and restores the previous frame.
// ─────────────────────────────────────────────

/// Borderless panels refuse key status by default; we need it for the text field.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@available(macOS 14.2, *)
@MainActor
class OverlayWindowController {

    private var panel: OverlayPanel!
    private var isVisible = true
    private let viewModel = OverlayViewModel()

    private let defaultSize = NSSize(width: 440, height: 640)
    private let minSize = NSSize(width: 380, height: 480)
    private let pillSize = NSSize(width: 440, height: 52)
    private var expandedFrame: NSRect?

    func createOverlay() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let saved = UserDefaults.standard.string(forKey: "wk.windowFrame").map(NSRectFromString)
        let initial: NSRect
        if let saved, saved.width >= minSize.width, saved.height >= minSize.height, screenFrame.intersects(saved) {
            initial = saved
        } else {
            initial = NSRect(
                x: screenFrame.maxX - defaultSize.width - 40,
                y: screenFrame.midY - defaultSize.height / 2,
                width: defaultSize.width,
                height: defaultSize.height
            )
        }

        panel = OverlayPanel(
            contentRect: initial,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.minSize = minSize
        panel.maxSize = NSSize(width: 1600, height: 1200)

        // Excluded from screen sharing / screenshots while Ghost Mode is on
        panel.sharingType = .none

        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true

        viewModel.onCollapseChanged = { [weak self] collapsed in self?.setCollapsed(collapsed) }
        viewModel.onToggleGhostMode = { [weak self] enabled in self?.setGhostMode(enabled) }
        viewModel.onFocusWindow = { [weak self] in self?.focusWindow() }
        viewModel.onClose = { [weak self] in self?.hideOverlay() }

        let hostingView = NSHostingView(rootView: TeachingOverlayView(viewModel: viewModel))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.saveFrame() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.saveFrame() }
        }

        panel.orderFrontRegardless()
    }

    private func saveFrame() {
        guard !viewModel.isCollapsed else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "wk.windowFrame")
    }

    // MARK: - Collapse / expand

    private func setCollapsed(_ collapsed: Bool) {
        guard let panel else { return }
        if collapsed {
            expandedFrame = panel.frame
            panel.minSize = pillSize
            panel.styleMask.remove(.resizable)
            let f = panel.frame
            let newFrame = NSRect(x: f.midX - pillSize.width / 2, y: f.maxY - pillSize.height,
                                  width: pillSize.width, height: pillSize.height)
            panel.setFrame(newFrame, display: true, animate: true)
        } else {
            panel.styleMask.insert(.resizable)
            panel.minSize = minSize
            let f = panel.frame
            let target = expandedFrame ?? NSRect(x: f.midX - defaultSize.width / 2, y: f.maxY - defaultSize.height,
                                                 width: defaultSize.width, height: defaultSize.height)
            panel.setFrame(target, display: true, animate: true)
        }
        panel.invalidateShadow()
    }

    // MARK: - Visibility

    func toggle() {
        isVisible ? hideOverlay() : showOverlay()
    }

    func showOverlay() {
        panel.orderFrontRegardless()
        isVisible = true
    }

    func hideOverlay() {
        panel.orderOut(nil)
        isVisible = false
    }

    func focusWindow() {
        guard let panel else { return }
        if !isVisible { showOverlay() }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func setGhostMode(_ enabled: Bool) {
        panel.sharingType = enabled ? .none : .readOnly
        viewModel.isGhostMode = enabled
    }

    func setOpacity(_ value: Double) {
        panel.alphaValue = CGFloat(value)
    }

    var model: OverlayViewModel { viewModel }
}
