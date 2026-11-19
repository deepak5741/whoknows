import AppKit
import SwiftUI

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

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Create the invisible overlay
        overlayController = OverlayWindowController()
        overlayController.createOverlay()

        // 2. Create menu bar icon
        setupStatusBar()
        setupEditMenu()

        // 3. Register global keyboard shortcuts
        setupHotkeys()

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

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "🎓 Who Knows", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        let toggleItem = NSMenuItem(title: "Toggle Overlay (⌘\\)", action: #selector(toggleOverlay), keyEquivalent: "\\")
        toggleItem.keyEquivalentModifierMask = [.command]
        menu.addItem(toggleItem)

        let showItem = NSMenuItem(title: "Show Overlay (Tab+S twice)", action: #selector(showOverlay), keyEquivalent: "")
        menu.addItem(showItem)

        let hideItem = NSMenuItem(title: "Hide Overlay (Tab+H)", action: #selector(hideOverlay), keyEquivalent: "")
        menu.addItem(hideItem)

        let focusItem = NSMenuItem(title: "Focus Mode — 0% Translucent (Tab+F / ⌥F)", action: #selector(toggleFocusMode), keyEquivalent: "f")
        focusItem.keyEquivalentModifierMask = [.option]
        menu.addItem(focusItem)

        let muteItem = NSMenuItem(title: "Mute / Unmute Me (⌘M)", action: #selector(toggleMute), keyEquivalent: "m")
        muteItem.keyEquivalentModifierMask = [.command]
        menu.addItem(muteItem)

        let othersMuteItem = NSMenuItem(title: "Mute / Unmute Other Person (⌘⇧M)", action: #selector(toggleOthersMute), keyEquivalent: "m")
        othersMuteItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(othersMuteItem)

        let ghostItem = NSMenuItem(title: "Share View with Other Person (⌘⇧G)", action: #selector(toggleGhostMode), keyEquivalent: "g")
        ghostItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(ghostItem)

        let adviceItem = NSMenuItem(title: "What should I say? (⌘K)", action: #selector(requestAdvice), keyEquivalent: "k")
        adviceItem.keyEquivalentModifierMask = [.command]
        menu.addItem(adviceItem)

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

    // ── Global Keyboard Shortcuts ──
    private func setupHotkeys() {
        let handleKey: (NSEvent) -> Bool = { [weak self] event in
            guard let self = self else { return false }
            let flags = event.modifierFlags
            let chars = event.charactersIgnoringModifiers ?? ""

            // Track Tab key down / up (Virtual Keycode 48 = Tab)
            if event.keyCode == 48 {
                self.isTabPressed = (event.type == .keyDown)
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

            // Tab + F (or ⌥F): Toggle Focus Mode (0% transparency + key focus)
            if (event.type == .keyDown && event.keyCode == 3 && self.isTabPressed) ||
               (event.type == .keyDown && flags.contains(.option) && chars.lowercased() == "f") {
                self.toggleFocusMode()
                return true
            }

            // ⌘\ or ⌘⇧O: Toggle overlay / Collapse
            if event.type == .keyDown && ((flags.contains(.command) && chars == "\\") ||
               (flags.contains([.command, .shift]) && chars.lowercased() == "o")) {
                self.toggleOverlay()
                return true
            }

            // ⌘⇧M: Toggle Others Mute
            if event.type == .keyDown && flags.contains([.command, .shift]) && chars.lowercased() == "m" {
                self.toggleOthersMute()
                return true
            }

            // ⌘⇧G: Toggle Ghost Mode (Share view with other person)
            if event.type == .keyDown && flags.contains([.command, .shift]) && chars.lowercased() == "g" {
                self.toggleGhostMode()
                return true
            }

            // ⌘M: Toggle Mic Mute (Me)
            if event.type == .keyDown && flags.contains(.command) && chars.lowercased() == "m" {
                self.toggleMute()
                return true
            }

            // ⌘K: "What should I say?"
            if event.type == .keyDown && flags.contains(.command) && chars.lowercased() == "k" {
                self.requestAdvice()
                return true
            }

            // ⌘Return: Start/Stop listening
            if event.type == .keyDown && flags.contains(.command) && (chars == "\r" || chars == "\n") {
                self.overlayController.model.toggleRecording()
                return true
            }

            return false
        }

        NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            _ = handleKey(event)
        }

        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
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
}
