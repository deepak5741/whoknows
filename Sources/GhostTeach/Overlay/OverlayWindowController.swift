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
    private let compactDefault = NSSize(width: 580, height: 470)
    private let compactMin = NSSize(width: 440, height: 300)
    private let compactPill = NSSize(width: 580, height: 50)
    /// ISSUE: the overlay could never be taller than 760 pt, even when stretched.
    /// CAUSE: a fixed cap added earlier to stop a growing transcript from pushing the
    ///        window off screen.
    /// FIX:   the cap is now the screen's height, so the user decides the size by
    ///        dragging a corner. Content still can't grow the window by itself, because
    ///        hostingView.sizingOptions = [] (that was the real fix for the old problem).
    private var maxHeight: CGFloat { screenFrame.height }

    /// ISSUE: after stretching, the overlay snapped back to 60% of the screen width on the
    ///        next launch or layout switch, so it felt fixed.
    /// CAUSE: the width was always recomputed as 60% of the screen; only the height was saved.
    /// FIX:   the size the user last dragged it to wins. 60% wide is only the first-launch default.
    private var defaultSize: NSSize {
        if let saved = savedFrame() { return saved.size }
        let h = (viewModel.isCompactStyle ? compactDefault : fullDefault).height
        return NSSize(width: (screenFrame.width * 0.6).rounded(), height: h)
    }
    private var minSize: NSSize { viewModel.isCompactStyle ? compactMin : fullMin }
    private var pillSize: NSSize { viewModel.isCompactStyle ? compactPill : fullPill }
    private var frameKey: String { viewModel.isCompactStyle ? "wk.windowFrame.compact" : "wk.windowFrame" }
    private var expandedFrame: NSRect?

    private var screenFrame: NSRect {
        (panel?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Keep a frame on screen and within sane limits (height ≤ maxHeight and ≤ screen).
    private func fit(_ r: NSRect, min: NSSize? = nil) -> NSRect {
        let sf = screenFrame
        let minS = min ?? minSize
        var f = r
        f.size.width = Swift.min(Swift.max(f.width, minS.width), sf.width)
        f.size.height = Swift.min(Swift.max(f.height, minS.height), sf.height)
        f.origin.x = Swift.min(Swift.max(f.minX, sf.minX), sf.maxX - f.width)
        f.origin.y = Swift.min(Swift.max(f.minY, sf.minY), sf.maxY - f.height)
        return f
    }

    /// Saved size for the current layout — only trusted if it is a normal size
    private func savedFrame() -> NSRect? {
        guard let r = UserDefaults.standard.string(forKey: frameKey).map(NSRectFromString),
              r.width >= minSize.width, r.height >= minSize.height,
              r.height <= maxHeight else { return nil }
        return r
    }

    func createOverlay() {
        let sf = screenFrame
        // Centered near the top of the screen, 60% of its width
        let size = defaultSize
        // Reopen where and how big the user left it (saved after every resize/move).
        // First launch only: centered near the top, 60% of the screen wide.
        let initial = fit(savedFrame() ?? NSRect(x: sf.midX - size.width / 2, y: sf.maxY - size.height - 40,
                                                 width: size.width, height: size.height))

        panel = OverlayPanel(
            contentRect: initial,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.minSize = minSize
        // No hard maximum: the corner grips (ResizeGrips.swift) clamp to the screen instead
        panel.maxSize = NSSize(width: 10_000, height: 10_000)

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
        // The window size is ours to control. By default NSHostingView resizes the window
        // to fit the SwiftUI content, which let a growing transcript push the overlay
        // taller than the screen (saved frames reached 1087 pt).
        hostingView.sizingOptions = []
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
        // Dev only: WK_AUTOSTART=1 starts listening on launch (audio pipeline checks)
        if ProcessInfo.processInfo.environment["WK_AUTOSTART"] == "1" { viewModel.startSession() }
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
        vm.showSessionSetup = false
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
            ("live-no-transcript", { vm.showLiveTranscript = false }),
            ("listening-wave", { vm.showLiveTranscript = false; vm.speakingWho = "Others" }),
            ("auto-countdown", { vm.speakingWho = nil; vm.autoAnswerCountdown = 3 }),
            ("after-assist", {
                vm.showLiveTranscript = true
                vm.qaHistory = [QAEntry(question: "Can you walk me through a DCF?", sessionTime: "04:12", answer: sample, isLoading: false)]
                vm.selectedIndex = 0
                for i in vm.dialogueList.indices { vm.dialogueList[i].isOpen = false }   // what Assist does
            }),
            ("code", {
                let code = """
                import { ref } from 'vue';

                function debounce(fn, delay) {
                  let timeoutId = null;
                  return (...args) => {
                    clearTimeout(timeoutId);
                    timeoutId = setTimeout(() => fn(...args), delay);
                  };
                }

                export default {
                  setup() {
                    const query = ref('');
                    const search = debounce(q => fetch(`/api/search?q=${encodeURIComponent(q)}`), 500);
                    const onInput = e => { query.value = e.target.value; search(query.value); };
                    return { query, onInput };
                  }
                };
                """
                let a = AnswerModel(sayThis: "I'd write a small debounce helper with a closure-held timer and call it from the input handler.",
                                    keyPoints: ["Timer. Each call clears the pending timeout and starts a new one.",
                                                "Complexity. O(1) time and space per call."],
                                    likelyFollowUp: "How would you add a leading-edge option?", code: code, codeLanguage: "javascript")
                vm.qaHistory = [QAEntry(question: "Debounce in Vue", sessionTime: "05:01", answer: a, isLoading: false)]
                vm.selectedIndex = 0
            }),
            ("code-scrolled", {
                // Long code line so sideways scrolling has somewhere to go
                if var a = vm.qaHistory.first?.answer {
                    a.code += "\nconst veryLongLine = items.filter(i => i.active && i.region === 'IN').map(i => ({ id: i.id, total: i.price * i.qty })).reduce((s, x) => s + x.total, 0);"
                    vm.qaHistory[0].answer = a
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.scrollAnswer(dx: 0, dy: 1); self.scrollAnswer(dx: 0, dy: 1)
                    self.scrollAnswer(dx: 1, dy: 0); self.scrollAnswer(dx: 1, dy: 0)
                }
            }),
            ("setup-empty", { vm.showSessionSetup = true; SessionContext.shared.showPreview(items: [], notes: "") }),
            ("setup", {
                SessionContext.shared.showPreview(items: [
                    ContextItem(name: "Arjun_Mehta_Resume.pdf", kind: "PDF", text: String(repeating: "x", count: 2400)),
                    ContextItem(name: "Senior_Frontend_JD.docx", kind: "Word", text: String(repeating: "x", count: 1300)),
                    ContextItem(name: "team-org-chart.png", kind: "Image", text: "x", note: "Read with OCR"),
                ], notes: "Role: Senior Frontend Engineer\nCompany: PayNest, final round with the CTO\nKeep answers short and simple.")
            }),
            ("setup-light", { self.viewModel.isDarkTheme = false }),
            ("compact", { vm.showSessionSetup = false; self.viewModel.isDarkTheme = true }),
            ("compact-screen-batch", { vm.previewScreenBatch(2, .bug, countdown: 3) }),
            ("full-screen-batch", { vm.isCompactStyle = false }),
            ("full-history-many", {
                vm.previewScreenBatch(0, .general, countdown: 0)
                let qs = ["Tell me about yourself", "Why this company?", "Explain closures", "What is a promise?",
                          "Design a URL shortener", "How does React render?", "SQL vs NoSQL?", "What is Docker?",
                          "Explain CI/CD", "Biggest weakness?", "A time you failed", "How do you test code?",
                          "What is REST?", "Explain event loop", "Questions for us?"]
                vm.qaHistory = qs.enumerated().map { i, q in
                    QAEntry(question: q, sessionTime: String(format: "%02d:%02d", i, i * 3 % 60),
                            answer: AnswerModel(sayThis: "Sample answer \(i + 1): \(q)", keyPoints: [], likelyFollowUp: ""), isLoading: false)
                }
                vm.selectedIndex = 2
            }),
            ("compact-light", { vm.isCompactStyle = true; vm.previewScreenBatch(0, .general, countdown: 0); self.viewModel.isDarkTheme = false }),
            ("compact-hidden", { self.viewModel.isDarkTheme = true; self.viewModel.toggleCollapsed() }),
            ("shortcuts", {
                // Render the shortcut editor on its own (it sits at the bottom of Settings)
                ShortcutStore.shared.recording = .code
                let view = ShortcutEditor().environment(\.wk, WKTheme.dark)
                    .padding(16).frame(width: 520).background(Color(white: 0.11))
                let r = ImageRenderer(content: view)
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(prefix)-shortcut-editor.png"))
                }
                ShortcutStore.shared.recording = nil
            }),
            ("settings", { ShortcutStore.shared.recording = nil; self.viewModel.openSettings(); self.viewModel.apiKeyDraft = "AIzaSyExampleKey123"; self.viewModel.apiKeyStatus = "Saved and verified" }),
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
        guard panel.frame.height <= maxHeight else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: frameKey)
    }

    /// Switch between compact and full layout, keeping the top edge in place
    private func applyStyle() {
        guard let panel else { return }
        expandedFrame = nil
        let f = panel.frame
        var size = defaultSize
        if viewModel.isCollapsed { size = pillSize }
        panel.minSize = viewModel.isCollapsed ? pillSize : minSize
        let target = NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
        panel.setFrame(fit(target, min: viewModel.isCollapsed ? pillSize : minSize), display: true, animate: true)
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
            panel.setFrame(fit(target), display: true, animate: true)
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

    // MARK: - Keyboard scrolling of the answer

    /// Scroll the answer by keyboard: dy = ±1 scrolls the biggest vertical scroll area
    /// (the answer), dx = ±1 scrolls the widest horizontal one (code block).
    func scrollAnswer(dx: CGFloat, dy: CGFloat) {
        guard let root = panel?.contentView else { return }
        if !isVisible { showOverlay() }
        var all: [NSScrollView] = []
        func walk(_ v: NSView) {
            if let sv = v as? NSScrollView, !sv.isHiddenOrHasHiddenAncestor, sv.documentView != nil { all.append(sv) }
            v.subviews.forEach(walk)
        }
        walk(root)
        func overflow(_ sv: NSScrollView) -> CGSize {
            let doc = sv.documentView!.frame.size, clip = sv.contentView.bounds.size
            return CGSize(width: doc.width - clip.width, height: doc.height - clip.height)
        }
        let horizontal = dx != 0
        let candidates = all.filter { horizontal ? overflow($0).width > 1 : overflow($0).height > 1 }
        guard let sv = candidates.max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else { return }

        let clip = sv.contentView
        let over = overflow(sv)
        var origin = clip.bounds.origin
        if horizontal {
            let step = max(80, clip.bounds.width * 0.4)
            origin.x = min(max(origin.x + dx * step, 0), over.width)
        } else {
            let step = max(80, clip.bounds.height * 0.6)
            // Flipped documents grow downwards (y = 0 is the top)
            let down = sv.documentView!.isFlipped ? dy : -dy
            origin.y = min(max(origin.y + down * step, 0), over.height)
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            clip.animator().setBoundsOrigin(origin)
        }
        sv.reflectScrolledClipView(clip)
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
