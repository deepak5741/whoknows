import AppKit

// ─────────────────────────────────────────────
// Who Knows — Entry Point
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@main
struct WhoKnowsApp {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--selftest"), i + 1 < args.count {
            SelfTest.run(path: args[i + 1])
        }
        if args.contains("--transcript-test") {
            MainActor.assumeIsolated { SelfTest.transcriptTest() }
        }
        if let i = args.firstIndex(of: "--ask"), i + 1 < args.count {
            SelfTest.ask(args[i + 1])
        }
        let app = NSApplication.shared
        let delegate = GhostTeachAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
