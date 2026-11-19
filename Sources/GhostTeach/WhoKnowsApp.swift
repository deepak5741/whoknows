import AppKit

// ─────────────────────────────────────────────
// Who Knows — Entry Point
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@main
struct WhoKnowsApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = GhostTeachAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
