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

    // Full layout sizes
    private let fullDefault = NSSize(width: 440, height: 640)
    private let fullMin = NSSize(width: 380, height: 480)
    private let fullPill = NSSize(width: 440, height: 52)
    // Compact layout sizes (control bar + drop-down panel)
    private let compactDefault = NSSize(width: 520, height: 470)
    private let compactMin = NSSize(width: 440, height: 300)
    private let compactPill = NSSize(width: 520, height: 50)

    private var defaultSize: NSSize { viewModel.isCompactStyle ? compactDefault : fullDefault }
    private var minSize: NSSize { viewModel.isCompactStyle ? compactMin : fullMin }
    private var pillSize: NSSize { viewModel.isCompactStyle ? compactPill : fullPill }
    private var frameKey: String { viewModel.isCompactStyle ? "wk.windowFrame.compact" : "wk.windowFrame" }
    private var expandedFrame: NSRect?

    func createOverlay() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let saved = UserDefaults.standard.string(forKey: frameKey).map(NSRectFromString)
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
        // Dev only: WK_CAPTURABLE=1 lets screenshots see the window for UI checks
        if ProcessInfo.processInfo.environment["WK_CAPTURABLE"] == "1" {
            panel.sharingType = .readOnly
        }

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
        viewModel.onStyleChanged = { [weak self] _ in self?.applyStyle() }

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
        if let path = ProcessInfo.processInfo.environment["WK_SNAPSHOT"] { snapshot(to: path) }
    }

    /// Dev only: WK_SNAPSHOT=/path/prefix renders sample states to PNGs for UI review
    private func snapshot(to prefix: String) {
        let sample = AnswerModel(
            sayThis: "A discounted cash flow model values a company by projecting future free cash flows and discounting them to today using the WACC.",
            keyPoints: ["Cash flows. Forecast free cash flow for 5 to 10 years.",
                        "Discount. Use WACC to bring each year back to present value.",
                        "Terminal value. Capture everything after the forecast window."],
            likelyFollowUp: "How would you pick the terminal growth rate?")
        // A long back-and-forth before pressing Assist
        let vm = viewModel
        func say(_ who: String, _ text: String, _ secondsAgo: Double) {
            vm.applyTranscript(.init(speaker: who, utteranceID: UUID(), text: text, isFinal: true,
                                     timestamp: Date().addingTimeInterval(-secondsAgo)))
        }
        func fillRound() {
            vm.sessionStartedAt = Date().addingTimeInterval(-120)
            say("Others", "Okay, so let's move to valuation.", 40)
            say("Me", "Sure.", 37)
            say("Others", "Can you walk me through how you'd value a company using a DCF,", 33)
            say("Others", "and what are the main assumptions you'd be careful about?", 27)
            say("Me", "Yes, so I'd start with the free cash flow forecast, then", 22)
            say("Others", "And take your time, we have about ten minutes.", 18)
            say("Me", "the discount rate, and then the terminal value.", 14)
        }
        let shots: [(String, () -> Void)] = [
            ("live-round", { vm.isRecording = true; vm.sessionDuration = 252; fillRound() }),
            ("after-assist", {
                vm.qaHistory = [QAEntry(question: "Can you walk me through a DCF?", sessionTime: "04:12", answer: sample, isLoading: false)]
                vm.selectedIndex = 0
                for i in vm.dialogueList.indices { vm.dialogueList[i].isOpen = false }   // what Assist does
            }),
            ("compact", {}),
            ("compact-light", { self.viewModel.isDarkTheme = false }),
            ("compact-hidden", { self.viewModel.isDarkTheme = true; self.viewModel.toggleCollapsed() }),
            ("settings", { self.viewModel.openSettings(); self.viewModel.apiKeyDraft = "AIzaSyExampleKey123"; self.viewModel.apiKeyStatus = "Saved and verified" }),
        ]
        func run(_ i: Int) {
            guard i < shots.count else { NSApp.terminate(nil); return }
            shots[i].1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard let view = self.panel.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(prefix)-\(shots[i].0).png"))
                run(i + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { run(0) }
    }

    private func saveFrame() {
        guard !viewModel.isCollapsed else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: frameKey)
    }

    /// Switch between compact and full layout, keeping the top edge in place
    private func applyStyle() {
        guard let panel else { return }
        expandedFrame = nil
        let f = panel.frame
        let saved = UserDefaults.standard.string(forKey: frameKey).map(NSRectFromString)
        var size = defaultSize
        if let saved, saved.width >= minSize.width, saved.height >= minSize.height { size = saved.size }
        if viewModel.isCollapsed { size = pillSize }
        panel.minSize = viewModel.isCollapsed ? pillSize : minSize
        let target = NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
        panel.setFrame(target, display: true, animate: true)
        panel.invalidateShadow()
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
