import AppKit
import ScreenCaptureKit

// ─────────────────────────────────────────────
// Clipboard + screen reading, both only on the user's shortcut.
//
// Clipboard: a baseline is taken when the session starts. Only something
// copied after that (and not by Who Knows itself) is ever read.
//
// Screen: one still image of the display under the mouse via ScreenCaptureKit,
// with Who Knows' own windows left out. No sound, no flash, no focus change,
// no cursor movement. macOS needs the Screen Recording permission once.
// ─────────────────────────────────────────────

@MainActor
final class ClipboardWatcher {
    static let shared = ClipboardWatcher()

    private var baseline = NSPasteboard.general.changeCount
    private var ownCopies: Set<Int> = []

    /// Start of a session: anything on the clipboard now is ignored
    func beginSession() {
        baseline = NSPasteboard.general.changeCount
        ownCopies.removeAll()
    }

    /// Call right after Who Knows itself writes to the clipboard (Copy answer / Copy code)
    func markOwnCopy() { ownCopies.insert(NSPasteboard.general.changeCount) }

    enum Copied { case text(String), image(Data) }

    /// What the user copied during this session — nil if nothing new
    func copiedThisSession() -> Copied? {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != baseline, !ownCopies.contains(count) else { return nil }
        if let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return .text(String(s.prefix(20_000)))
        }
        if let img = NSImage(pasteboard: pb), let jpeg = jpegData(img) {
            return .image(jpeg)
        }
        return nil
    }
}

@available(macOS 14.2, *)
enum ScreenReader {
    enum Failure: Error { case noPermission, noDisplay, failed(String) }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the macOS permission prompt (only the first time) — use from Settings, before a call
    @discardableResult static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// One silent screenshot of the display under the mouse, without Who Knows' windows, as JPEG
    static func capture() async -> Result<Data, Failure> {
        guard hasPermission else { return .failure(.noPermission) }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
            let screenID = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == screenID }) ?? content.displays.first else {
                return .failure(.noDisplay)
            }
            let mine = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])

            // Sharp enough to read code, small enough to send fast (long side ≤ 2000 px)
            let scale = screen?.backingScaleFactor ?? 2
            var w = Double(display.width) * scale, h = Double(display.height) * scale
            let shrink = min(1, 2000 / max(w, h))
            w *= shrink; h *= shrink
            let config = SCStreamConfiguration()
            config.width = Int(w)
            config.height = Int(h)
            config.showsCursor = false
            config.capturesAudio = false

            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let rep = NSBitmapImageRep(cgImage: image)
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else {
                return .failure(.failed("couldn't encode the screenshot"))
            }
            return .success(data)
        } catch {
            return .failure(.failed(error.localizedDescription))
        }
    }

}

/// NSImage → JPEG (copied images), long side ≤ 2000 px
func jpegData(_ image: NSImage) -> Data? {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let shrink = min(1, 2000 / Double(max(cg.width, cg.height)))
    let w = Int(Double(cg.width) * shrink), h = Int(Double(cg.height) * shrink)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let out = ctx.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
}

/// The macOS 26 permission behind "Read my screen".
/// macOS only lists an app under Screen & System Audio Recording after the app has asked once,
/// so Who Knows asks on its first launch (before any call) and never again on its own.
@available(macOS 14.2, *)
enum ScreenPermission {
    static let settingName = "Screen & System Audio Recording"
    static let path = "System Settings › Privacy & Security › Screen & System Audio Recording"

    static var granted: Bool { ScreenReader.hasPermission }

    private static let askedKey = "wk.askedScreenPermission"
    static var askedBefore: Bool { UserDefaults.standard.bool(forKey: askedKey) }

    /// First launch only: shows the macOS prompt, which also adds Who Knows to the list
    static func askOnFirstLaunch() {
        // Only the real app (not dev/snapshot runs), and only once
        guard Bundle.main.bundlePath.hasSuffix(".app"),
              ProcessInfo.processInfo.environment["WK_SNAPSHOT"] == nil,
              !granted, !askedBefore else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        ScreenReader.requestPermission()
    }

    /// Button press: ask (adds the app to the list), then open the exact Settings page
    static func allow() {
        UserDefaults.standard.set(true, forKey: askedKey)
        if !ScreenReader.requestPermission() { openSettings() }
        register()
    }

    /// ISSUE: after Fix permission removed the old record, Who Knows did not come back into
    ///        the Screen & System Audio Recording list, so it couldn't be switched on.
    /// CAUSE: on macOS 26, CGRequestScreenCaptureAccess can stay silent after a reset
    ///        (a known macOS bug reported on Apple's developer forums).
    /// FIX:   also make a ScreenCaptureKit request, the other way macOS registers the app.
    ///        Adding the app by hand with "+" remains the sure fallback (shown in the steps).
    static func register() {
        Task { _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
    }

    /// ISSUE: Screen reading said "off" even though Who Knows was switched ON in
    ///        Privacy & Security › Screen & System Audio Recording (ScreenCaptureKit error -3801).
    /// CAUSE: macOS saves the app's code signature with the grant. Older builds were ad-hoc
    ///        signed with a per-build hash, so the saved grant matched an old build only.
    ///        Switching it off and on keeps that old saved signature.
    /// FIX:   remove only Who Knows' own ScreenCapture record (tccutil reset), then ask again,
    ///        so the grant is saved for the current app. Builds now use a fixed identity
    ///        (see scripts/build-app.sh), so this is needed once, not after every update.
    static func resetAndAllow() {
        let id = Bundle.main.bundleIdentifier ?? "com.deepakrawat.WhoKnows"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ScreenCapture", id]
        try? p.run(); p.waitUntilExit()
        UserDefaults.standard.set(true, forKey: askedKey)
        ScreenReader.requestPermission()
        register()
        openSettings()
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// macOS applies the switch only after the app restarts
    static func relaunch() {
        let url = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; open \"\(url.path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }
}
