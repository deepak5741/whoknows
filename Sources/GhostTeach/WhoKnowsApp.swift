import AppKit

// ─────────────────────────────────────────────
// Who Knows — Entry Point
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@main
struct WhoKnowsApp {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)   // line-buffered logs, also when piped to a file
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--selftest"), i + 1 < args.count {
            SelfTest.run(path: args[i + 1])
        }
        // WhoKnows --fix-terms "text" …: prints the tech-term correction of each line
        if let i = args.firstIndex(of: "--fix-terms") {
            for line in args[(i + 1)...] {
                print(WhisperTranscriptionEngine.fixTerms(line, vocabulary: WhisperTranscriptionEngine.vocabulary))
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--context-ask"), i + 1 < args.count {
            SelfTest.contextAsk(args[i + 1], files: Array(args[(i + 2)...]))
        }
        if args.contains("--screen-test") {
            let i = args.firstIndex(of: "--screen-test")!
            SelfTest.screenTest(out: i + 1 < args.count ? args[i + 1] : nil)
        }
        if let i = args.firstIndex(of: "--image-ask"), i + 3 < args.count {
            SelfTest.imageAsk(args[i + 1], args[i + 2], Array(args[(i + 3)...]))
        }
        if args.contains("--screen-probe") { SelfTest.screenProbe() }
        if args.contains("--debounce-test") {
            MainActor.assumeIsolated { SelfTest.debounceTest() }
        }
        if args.contains("--autoanswer-test") {
            MainActor.assumeIsolated { SelfTest.autoAnswerTest() }
        }
        if args.contains("--clipboard-test") {
            MainActor.assumeIsolated { SelfTest.clipboardTest() }
        }
        if args.contains("--shortcut-test") {
            MainActor.assumeIsolated { SelfTest.shortcutTest() }
        }
        if args.contains("--transcript-test") {
            MainActor.assumeIsolated { SelfTest.transcriptTest() }
        }
        if let i = args.firstIndex(of: "--ask-code"), i + 1 < args.count {
            SelfTest.ask(args[i + 1], refinement: "code")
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
