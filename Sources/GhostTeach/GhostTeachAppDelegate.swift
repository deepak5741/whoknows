import AppKit
import SwiftUI
import Combine

// ─────────────────────────────────────────────
// App Delegate — Sets up the overlay + status bar
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@MainActor
class GhostTeachAppDelegate: NSObject, NSApplicationDelegate {

    var overlayController: OverlayWindowController!
    var statusItem: NSStatusItem!
    private var isTabPressed = false
    private var lastSTime: TimeInterval = 0
    private var shortcutObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Create the invisible overlay
        overlayController = OverlayWindowController()
        overlayController.createOverlay()

        // 2. Create menu bar icon
        setupStatusBar()
        setupEditMenu()

        // 3. Register global keyboard shortcuts
        setupHotkeys()

        // 4. First launch only: ask for screen reading now, never mid-call
        ScreenPermission.askOnFirstLaunch()

        // Mic is OFF by default on launch. User clicks Mic or presses ⌘⏎ to start.
        print("🎓 Who Knows is running (Mic is OFF by default).")
        print("   Press ⌘\\ to toggle overlay.")
        print("   Press ⌘M to mute/unmute.")
        print("   Press ⌘K for 'What should I say?'.")
        print("   Press Tab+F (or ⌥F) to toggle Focus Mode (0% transparency).")
    }

    // ── Menu Bar Icon ──
    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            if let logo = NSImage(contentsOfFile: "/Applications/Who Knows.app/Contents/Resources/AppLogo.png") ??
                          NSImage(contentsOfFile: "/Users/deepakrawat/GhostTeach/Resources/AppLogo.png") {
                logo.size = NSSize(width: 18, height: 18)
                logo.isTemplate = true
                button.image = logo
            } else {
                button.title = "W?K"
            }
            button.toolTip = "Who Knows — AI Co-Pilot"
        }

        setupStatusBarMenu()
    }

    /// Menu bar menu; each item shows the user's current shortcut
    private func setupStatusBarMenu() {
        let store = ShortcutStore.shared
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "🎓 Who Knows", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let items: [(ShortcutAction, Selector)] = [
            (.toggleOverlay, #selector(toggleOverlay)),
            (.toggleListening, #selector(toggleListening)),
            (.assist, #selector(requestAdvice)),
            (.readScreen, #selector(readScreenFromMenu)),
            (.askClipboard, #selector(askClipboardFromMenu)),
            (.muteMe, #selector(toggleMute)),
            (.muteOthers, #selector(toggleOthersMute)),
            (.focusMode, #selector(toggleFocusMode)),
            (.shareView, #selector(toggleGhostMode)),
        ]
        for (action, sel) in items {
            let keys = store.label(action)
            let item = NSMenuItem(title: keys.isEmpty ? action.title : "\(action.title)   \(keys)", action: sel, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: "Show Overlay (Tab+S twice)", action: #selector(showOverlay), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Hide Overlay (Tab+H)", action: #selector(hideOverlay), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let end = NSMenuItem(title: "End Session", action: #selector(endSessionFromMenu), keyEquivalent: "")
        end.target = self
        menu.addItem(end)
        let edit = NSMenuItem(title: "Change Shortcuts…", action: #selector(openShortcutSettings), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit Who Knows", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    // ── Edit menu ──
    // Menu-bar (LSUIElement) apps have no main menu, and without an Edit menu
    // ⌘V/⌘C/⌘X/⌘A never reach text fields — so the API key couldn't be pasted.
    private func setupEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit Who Knows", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    /// True while the user is typing in one of our text fields
    private func isEditingText(_ event: NSEvent) -> Bool {
        guard let window = event.window ?? NSApp.keyWindow else { return false }
        return window.firstResponder is NSText
    }

    @objc private func readScreenFromMenu() { perform(.readScreen) }
    @objc private func askClipboardFromMenu() { perform(.askClipboard) }

    // ── Global Keyboard Shortcuts ──
    private func setupHotkeys() {
        let handleKey: (NSEvent) -> Bool = { [weak self] event in
            guard let self = self else { return false }
            // Recording a new shortcut in Settings: the key press is the new shortcut
            if ShortcutStore.shared.recording != nil {
                return ShortcutStore.shared.capture(event)
            }
            let flags = event.modifierFlags
            let chars = event.charactersIgnoringModifiers ?? ""

            // Track Tab key down / up (Virtual Keycode 48 = Tab)
            if event.keyCode == 48 {
                self.isTabPressed = (event.type == .keyDown)
            }

            // User-configurable shortcuts first (Settings → Keyboard shortcuts), so they win
            // over the built-in Tab chords below. Every user-configurable shortcut (Settings → Keyboard shortcuts)
            if event.type == .keyDown, let action = ShortcutStore.shared.action(for: event) {
                self.perform(action)
                return true
            }

            // Tab + H (1 time): Hide overlay
            if event.type == .keyDown && ((event.keyCode == 4 && self.isTabPressed) ||
               (flags.contains(.option) && chars.lowercased() == "h")) {
                self.hideOverlay()
                return true
            }

            // Tab + S * 2 (press S twice while Tab is active, within 0.85s): Show overlay
            if event.type == .keyDown && ((event.keyCode == 1 && self.isTabPressed) ||
               (flags.contains(.option) && chars.lowercased() == "s")) {
                let now = Date().timeIntervalSince1970
                if now - self.lastSTime < 0.85 {
                    self.showOverlay()
                    self.lastSTime = 0
                } else {
                    self.lastSTime = now
                }
                return true
            }

            // Tab + F: Toggle Focus Mode (⌥F is a configurable shortcut) (0% transparency + key focus)
            if event.type == .keyDown && event.keyCode == 3 && self.isTabPressed {
                self.toggleFocusMode()
                return true
            }

            return false
        }

        NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            _ = handleKey(event)
        }
        // Menu titles follow the user's shortcuts
        shortcutObserver = ShortcutStore.shared.$combos.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.setupStatusBarMenu() }
        }

        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            if ShortcutStore.shared.recording != nil { return handleKey(event) ? nil : event }
            if let self, self.isEditingText(event), !event.modifierFlags.contains(.command) {
                if event.keyCode == 48 { self.isTabPressed = false }
                return event   // plain typing (incl. h/s/f) goes to the field
            }
            if handleKey(event) {
                return nil
            }
            return event
        }
    }

    // ── Actions ──

    @objc func toggleOverlay() {
        overlayController.toggle()
    }

    @objc func showOverlay() {
        overlayController.showOverlay()
    }

    @objc func hideOverlay() {
        overlayController.hideOverlay()
    }

    @objc func toggleFocusMode() {
        overlayController.model.toggleFocusMode()
    }

    @objc func toggleMute() {
        overlayController.model.toggleMute()
    }

    @objc func toggleOthersMute() {
        overlayController.model.toggleOthersMute()
    }

    @objc func toggleGhostMode() {
        overlayController.model.toggleGhostMode()
    }

    @objc func requestAdvice() {
        overlayController.model.requestWhatShouldISay()
    }

    @objc func toggleListening() {
        overlayController.model.toggleRecording()
    }

    @objc func endSessionFromMenu() {
        overlayController.showOverlay()
        overlayController.model.endSession()
    }

    @objc func openShortcutSettings() {
        overlayController.showOverlay()
        overlayController.model.openSettings()
    }

    /// Run the feature a shortcut is bound to
    private func perform(_ action: ShortcutAction) {
        let vm = overlayController.model
        let hasAnswer = vm.selectedEntry?.answer != nil && vm.selectedEntry?.isLoading == false
        switch action {
        case .toggleListening: vm.toggleRecording()
        case .assist: requestAdvice()
        case .muteMe: toggleMute()
        case .muteOthers: toggleOthersMute()
        case .shorter: if hasAnswer { vm.refine("shorter") }
        case .example: if hasAnswer { vm.refine("example") }
        case .deeper: if hasAnswer { vm.refine("deeper") }
        case .code: if hasAnswer { vm.refine("code") }
        case .followUp: if hasAnswer { vm.prepFollowUp() }
        case .recap: vm.recap()
        case .previousAnswer: vm.selectPrevious()
        case .nextAnswer: vm.selectNext()
        case .copyAnswer: vm.copySelectedAnswer()
        case .toggleOverlay: toggleOverlay()
        case .hideShowAnswers: vm.toggleCollapsed()
        case .focusMode: toggleFocusMode()
        case .shareView: toggleGhostMode()
        case .switchLayout: vm.setCompactStyle(!vm.isCompactStyle)
        case .scrollUp: overlayController.scrollAnswer(dx: 0, dy: -1)
        case .scrollDown: overlayController.scrollAnswer(dx: 0, dy: 1)
        case .scrollLeft: overlayController.scrollAnswer(dx: -1, dy: 0)
        case .scrollRight: overlayController.scrollAnswer(dx: 1, dy: 0)
        case .sessionContext: overlayController.showOverlay(); vm.openSessionSetup()
        case .endSession: overlayController.showOverlay(); vm.endSession()
        case .readScreen: vm.askAboutScreen()          // no focus change, no sound
        case .screenBug: vm.askAboutScreen(.bug)
        case .screenReview: vm.askAboutScreen(.review)
        case .screenOptimize: vm.askAboutScreen(.optimize)
        case .screenExplain: vm.askAboutScreen(.explain)
        case .askClipboard: vm.askAboutClipboard()
        }
    }
}
