import ScreenCaptureKit
import Foundation
import AVFoundation
import AppKit

// ─────────────────────────────────────────────
// Dev self-test:  WhoKnows --selftest <file.wav>
// Plays a file through the real segmenter + whisper pipeline in real
// time (with meeting-style background noise) and prints when partial
// and final transcripts arrive relative to the end of speech.
// ─────────────────────────────────────────────

enum SelfTest {
    static func run(path: String) -> Never {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData else {
            print("selftest: cannot read \(path)"); exit(1)
        }
        let rate = file.processingFormat.sampleRate
        let speech = Array(UnsafeBufferPointer(start: ch[0], count: Int(buf.frameLength)))
        let lead = Int(1.5 * rate), tail = Int(2.5 * rate)
        var signal = [Float](repeating: 0, count: lead) + speech + [Float](repeating: 0, count: tail)
        for i in signal.indices { signal[i] += Float.random(in: -0.006...0.006) }  // comfort noise
        // WK_TEST_NOISE_AT=<sec>: louder hiss starts mid-speech and stays (fan / AC turning on)
        if let at = ProcessInfo.processInfo.environment["WK_TEST_NOISE_AT"].flatMap(Double.init) {
            for i in Int(at * rate)..<signal.count { signal[i] += Float.random(in: -0.025...0.025) }
        }
        let speechEnd = Double(lead + speech.count) / rate
        var lastFinal = Date()

        let whisper = WhisperTranscriptionEngine()
        let seg = SpeechSegmenter(label: "selftest", minThreshold: 0.004, silenceToFlush: 0.5)
        seg.reset(sourceRate: rate)
        var t0 = Date()
        seg.onSegment = { s in
            whisper.transcribe(samples: s.samples16k, speaker: "Others", utteranceID: s.utteranceID, isFinal: s.isFinal, timestamp: s.startedAt)
        }
        whisper.onResult = { r in
            let t = Date().timeIntervalSince(t0) - speechEnd
            print(String(format: "%@ %+.2fs after speech ended: %@", r.isFinal ? "FINAL  " : "partial", t, r.text))
            if r.isFinal { lastFinal = Date() }
        }
        // Exit once all audio is played and no new final arrived for 2.5 s
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            if Date().timeIntervalSince(t0) > speechEnd + 5, Date().timeIntervalSince(lastFinal) > 5 { exit(0) }
        }

        // wait for whisper-server to warm up
        Thread.sleep(forTimeInterval: 8)
        t0 = Date()
        DispatchQueue.global().async {
            let chunk = 512
            var i = 0
            while i < signal.count {
                seg.feed(Array(signal[i..<min(i + chunk, signal.count)]))
                i += chunk
                let due = t0.addingTimeInterval(Double(i) / rate)
                let wait = due.timeIntervalSinceNow
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + speechEnd + 12) { print("selftest: timed out"); exit(2) }
        RunLoop.main.run()
        exit(0)
    }

    /// WhoKnows --ask "question": runs the real Gemini path and prints timing
    static func ask(_ question: String, refinement: String = "standard") -> Never {
        let brain = TeachingBrain()
        Task {
            for q in (refinement == "code" ? [question] : [question, question]) {
                let t = Date()
                let a = await brain.getStructuredAnswer(question: q, refinement: refinement)
                print(String(format: "%.2fs  model=%@  error=%@", Date().timeIntervalSince(t), brain.activeModel ?? "-", brain.lastError ?? "none"))
                print("  say: \(a.sayThis)")
                a.keyPoints.forEach { print("  • \($0)") }
                print("  next: \(a.likelyFollowUp)")
                if !a.code.isEmpty { print("  code (\(a.codeLanguage), \(a.code.components(separatedBy: "\n").count) lines):\n\(a.code)") }
            }
            exit(0)
        }
        RunLoop.main.run()
        exit(0)
    }

    /// WhoKnows --transcript-test: scripted interleaved conversation through the real
    /// transcript model. Checks blocks keep growing per speaker until ⌘K seals them.
    @available(macOS 14.2, *)
    @MainActor static func transcriptTest() -> Never {
        let vm = OverlayViewModel()
        vm.sessionStartedAt = Date().addingTimeInterval(-60)
        let t = Date()
        let (a, b, c, d, e) = (UUID(), UUID(), UUID(), UUID(), UUID())
        func r(_ who: String, _ id: UUID, _ text: String, final: Bool) {
            vm.applyTranscript(.init(speaker: who, utteranceID: id, text: text, isFinal: final, timestamp: t))
        }
        func dump(_ label: String) {
            print("── \(label)")
            for (i, item) in vm.dialogueList.enumerated() {
                print("  [\(i)] \(item.speaker == "Me" ? "You " : "Them")\(item.isOpen ? " (open)" : "       ") \(item.isPartial ? "~" : " ") \(item.text)")
            }
        }
        r("Others", a, "So tell me about", final: false)
        r("Me", b, "Sure", final: true)
        r("Others", a, "So tell me about a project you led.", final: true)
        r("Others", c, "What was the hardest", final: false)
        r("Me", d, "In my last role I", final: false)
        r("Others", c, "What was the hardest part?", final: true)
        r("Others", a, "So tell me", final: false)          // late partial — must be ignored
        r("Me", d, "In my last role I led payments.", final: true)
        dump("Round 1 while talking (expect ONE Them block, ONE You block)")
        print("  ⌘K question sent → \"\(vm.dialogueList.first { $0.speaker == "Others" }!.text)\"")
        vm.requestWhatShouldISay()
        r("Others", e, "Okay, and how did you measure success?", final: true)
        dump("After ⌘K + new question (expect old blocks sealed, NEW open Them block)")
        exit(0)
    }
}

extension SelfTest {
    /// WhoKnows --shortcut-test: records, conflicts, matching and persistence of shortcuts
    @MainActor static func shortcutTest() -> Never {
        let store = ShortcutStore.shared
        store.resetAll()
        func key(_ code: UInt16, _ chars: String, _ mods: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        }
        var ok = true
        func check(_ label: String, _ cond: Bool) { print((cond ? "PASS " : "FAIL ") + label); ok = ok && cond }

        check("default ⌘4 → code", store.action(for: key(21, "4", .command)) == .code)
        check("⌘⇧4 is not ⌘4", store.action(for: key(21, "4", [.command, .shift])) == nil)
        // Record ⌃⌥C for code
        store.recording = .code
        _ = store.capture(key(8, "c", [.control, .option]))
        check("recorded ⌃⌥C for code", store.label(.code) == "⌃⌥C" && store.recording == nil)
        check("⌃⌥C fires code", store.action(for: key(8, "c", [.control, .option])) == .code)
        check("old ⌘4 no longer fires", store.action(for: key(21, "4", .command)) == nil)
        // Plain letter rejected
        store.recording = .recap
        _ = store.capture(key(15, "r", []))
        check("plain R rejected, still recording", store.recording == .recap && store.combo(for: .recap) == nil)
        // Conflict: give recap ⌘K (assist's) → assist loses it
        _ = store.capture(key(40, "k", .command))
        check("⌘K moved to recap", store.action(for: key(40, "k", .command)) == .recap && store.combo(for: .assist) == nil)
        print("  notice: \(store.notice ?? "-")")
        // Delete clears
        store.recording = .example
        _ = store.capture(key(51, "\u{7f}", []))
        check("Delete removes example shortcut", store.combo(for: .example) == nil)
        // Esc cancels
        store.recording = .deeper
        _ = store.capture(key(53, "\u{1b}", []))
        check("Esc keeps ⌘3 for deeper", store.label(.deeper) == "⌘3" && store.recording == nil)
        // F-key without modifiers allowed
        store.recording = .copyAnswer
        _ = store.capture(key(96, "\u{F708}", []))
        check("F5 for copy answer", store.label(.copyAnswer) == "F5")
        // Persistence round-trip
        let saved = UserDefaults.standard.data(forKey: "wk.shortcuts")
        check("saved to UserDefaults", saved != nil)
        store.reset(.assist)
        check("reset assist → ⌘K back, recap loses it", store.label(.assist) == "⌘K" && store.combo(for: .recap) == nil)
        store.resetAll()
        check("reset all → ⌘4 code again", store.label(.code) == "⌘4" && store.label(.example) == "⌘2")
        print(ok ? "ALL PASS" : "SOME FAILED")
        exit(ok ? 0 : 1)
    }
}

extension SelfTest {
    /// WhoKnows --context-ask "question" file1 file2 … : reads the files like the session
    /// setup screen does, prints what was read, then answers with that context.
    static func contextAsk(_ question: String, files: [String]) -> Never {
        var block = ""
        for f in files {
            switch SessionContext.extract(URL(fileURLWithPath: f)) {
            case .success(let item):
                print("✓ \(item.name) [\(item.kind)\(item.note.map { ", \($0)" } ?? "")] \(item.text.count) chars: \(item.text.prefix(90).replacingOccurrences(of: "\n", with: " ⏎ "))")
                block += "## \(item.kind): \(item.name)\n\(item.text)\n\n"
            case .failure(let e):
                print("✗ \((f as NSString).lastPathComponent): \(e.message)")
            }
        }
        guard !question.isEmpty else { exit(0) }
        let brain = TeachingBrain()
        brain.sessionContext = block
        Task {
            let t = Date()
            let a = await brain.getStructuredAnswer(question: question)
            print(String(format: "\n%.2fs model=%@ error=%@", Date().timeIntervalSince(t), brain.activeModel ?? "-", brain.lastError ?? "none"))
            print("say: \(a.sayThis)")
            a.keyPoints.forEach { print("  • \($0)") }
            exit(0)
        }
        RunLoop.main.run()
        exit(0)
    }
}

@available(macOS 14.2, *)
extension SelfTest {
    /// WhoKnows --screen-test [out.jpg]: permission check + one capture
    static func screenTest(out: String?) -> Never {
        print("permission: \(ScreenReader.hasPermission)")
        Task {
            let t = Date()
            switch await ScreenReader.capture() {
            case .success(let data):
                print(String(format: "captured %d KB in %.2fs", data.count / 1024, Date().timeIntervalSince(t)))
                if let out { try? data.write(to: URL(fileURLWithPath: out)); print("saved \(out)") }
            case .failure(let e): print("capture failed: \(e)")
            }
            exit(0)
        }
        RunLoop.main.run(); exit(0)
    }

    /// WhoKnows --image-ask <screen|screen-bug|screen-review|screen-optimize|screen-explain> "question" img1 [img2 …]
    /// The Read-screen answer path on saved images (several = one 5-second batch)
    static func imageAsk(_ mode: String, _ question: String, _ paths: [String]) -> Never {
        let jpegs = paths.compactMap { NSImage(contentsOfFile: $0).flatMap(jpegData) }
        guard let first = jpegs.first, jpegs.count == paths.count else { print("can't read image"); exit(1) }
        let brain = TeachingBrain()
        Task {
            let t = Date()
            let a = await brain.getStructuredAnswer(question: question, refinement: mode,
                                                    attachment: .init(data: first, mimeType: "image/jpeg", extra: Array(jpegs.dropFirst())))
            print(String(format: "[%@] %d image(s) %.2fs model=%@ error=%@", mode, jpegs.count, Date().timeIntervalSince(t), brain.activeModel ?? "-", brain.lastError ?? "none"))
            print("say: \(a.sayThis)")
            a.keyPoints.forEach { print("  • \($0)") }
            print(a.code.isEmpty ? "code: (none)" : "code:\n\(a.code)")
            exit(0)
        }
        RunLoop.main.run(); exit(0)
    }

    /// WhoKnows --debounce-test: two real screenshots 2 s apart → one request with both, then the batch is empty
    @MainActor static func debounceTest() -> Never {
        let vm = OverlayViewModel()
        var ok = true
        func check(_ l: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + l); ok = ok && c }
        let before = vm.qaHistory.count
        vm.askAboutScreen(.bug)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            check("1st shot waiting, nothing sent yet", vm.pendingShots == 1 && vm.qaHistory.count == before)
            vm.askAboutScreen()            // plain Read screen must not override "Find bug"
            try? await Task.sleep(nanoseconds: 4_000_000_000)   // 6 s after the 1st, ~4 s after the 2nd
            check("2nd shot joined the batch and restarted the timer", vm.pendingShots == 2 && vm.qaHistory.count == before)
            check("job stays Find bug", vm.pendingMode == .bug)
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            let e = vm.qaHistory.last
            check("sent once, as one request", vm.qaHistory.count == before + 1)
            check("request carries both screenshots", e?.attachment?.count == 2)
            check("as Find bug", e?.refinement == "screen-bug")
            check("batch emptied for the next context", vm.pendingShots == 0)
            vm.askAboutScreen(.explain)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            check("next screenshot starts a new batch of 1", vm.pendingShots == 1)
            vm.discardScreenshots()
            print(ok ? "ALL PASS" : "SOME FAILED"); exit(ok ? 0 : 1)
        }
        RunLoop.main.run(); exit(0)
    }

    /// WhoKnows --autoanswer-test: the auto-answer debounce. A question is heard, the countdown runs; talking
    /// again resets it; the answer is written once after the full quiet delay; a second question is answered too.
    @MainActor static func autoAnswerTest() -> Never {
        let vm = OverlayViewModel()
        vm.autoAnswer = true
        vm.autoAnswerDelay = 2
        vm.autoAnswerOnMyVoice = false
        var ok = true
        func check(_ l: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + l); ok = ok && c }
        func say(_ text: String, who: String = "Others", final: Bool = true, id: UUID = UUID()) {
            vm.applyTranscript(.init(speaker: who, utteranceID: id, text: text, isFinal: final, timestamp: Date()))
        }
        func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        func waitAnswered(_ n: Int) async { for _ in 0..<40 where vm.qaHistory.count < n || vm.qaHistory.last?.isLoading == true { await sleep(0.1) } }
        let before = vm.qaHistory.count
        Task { @MainActor in
            // 1. Question → countdown → one answer
            let q1 = UUID()
            say("Tell me about a time you led a team?", id: q1)
            check("question heard: countdown starts", vm.autoAnswerCountdown == 2)
            await sleep(1.0)
            // 2. Debounce on the voice: they talk again → timer resets (hidden), pause → full delay again
            vm.isRecording = true
            vm.noteSpeaking("Others", level: 0.3)
            check("talking again hides/resets the countdown", vm.autoAnswerCountdown == nil && vm.qaHistory.count == before)
            await sleep(0.5)
            vm.noteSpeaking("Others", level: 0.3)                 // still talking
            await sleep(1.0)                                       // 0.8 s after the last loud moment → restarts
            check("pause restarts the FULL countdown", vm.autoAnswerCountdown == 2)
            say("and how did you handle conflict", final: false)  // live words while talking → reset
            check("live words reset it too", vm.autoAnswerCountdown == nil)
            say("and how did you handle conflict")                // sentence finished → full wait again
            check("finished sentence starts the wait again", vm.autoAnswerCountdown == 2)
            await sleep(1.5)
            check("no answer before the full quiet delay", vm.qaHistory.count == before)
            await sleep(0.8)
            await waitAnswered(before + 1)
            check("answered once after the quiet delay", vm.qaHistory.count == before + 1)
            check("countdown cleared", vm.autoAnswerCountdown == nil)
            // Noise guard: sound without any new words for a while must not hold the countdown back
            vm.autoAnswerDelay = 5
            vm.isRecording = true
            say("Can you explain dependency injection")
            for _ in 0..<8 { vm.noteSpeaking("Others", level: 0.3); await sleep(0.4) }   // constant fan / AC noise, 3.2 s
            check("background noise does not block the countdown", vm.autoAnswerCountdown != nil)
            vm.cancelAutoAnswer(); vm.isRecording = false; vm.autoAnswerDelay = 2
            vm.requestWhatShouldISay()                             // seal that round
            await waitAnswered(before + 2)
            // 3. Late re-delivery of the answered sentence: no second answer
            say("Tell me about a time you led a team?", id: q1)
            check("late re-delivery does not start a countdown", vm.autoAnswerCountdown == nil)
            await sleep(2.5)
            check("still exactly one answer (no duplicate)", vm.qaHistory.count == before + 2)
            // 4. THE BUG: a second question (even with the same words) must be answered too
            say("Tell me about a time you led a team?")
            check("2nd question starts a countdown", vm.autoAnswerCountdown == 2)
            await sleep(2.5); await waitAnswered(before + 3)
            check("2nd question answered", vm.qaHistory.count == before + 3)
            say("What is a closure in JavaScript")
            await sleep(2.5); await waitAnswered(before + 4)
            check("3rd question answered", vm.qaHistory.count == before + 4)
            // THE OTHER BUG: the final speech-to-text pass timed out and came back empty → still answered
            let q9 = UUID()
            say("How do you handle a production outage", final: false, id: q9)   // live words shown
            say("", id: q9)                                                       // final failed → ""
            check("empty final keeps the live words and starts the wait", vm.autoAnswerCountdown == 2)
            await sleep(2.5); await waitAnswered(before + 5)
            check("and the question is answered", vm.qaHistory.count == before + 5)
            // 5. Statements never start the timer
            say("I worked at a bank for two years")
            check("a statement does not start the timer", vm.autoAnswerCountdown == nil)
            vm.cancelAutoAnswer()
            // 6. Question detection, own voice
            check("detects 'tell me about yourself'", OverlayViewModel.looksLikeQuestion("Tell me about yourself"))
            check("detects 'how does a closure work'", OverlayViewModel.looksLikeQuestion("so how does a closure work"))
            check("ignores a plain statement", !OverlayViewModel.looksLikeQuestion("I worked at a bank for two years"))
            vm.endSession()
            let base = vm.qaHistory.count
            vm.autoAnswerDelay = 1
            say("Tell me about yourself", who: "Me")
            check("my own voice ignored by default", vm.autoAnswerCountdown == nil)
            vm.autoAnswerOnMyVoice = true
            say("Tell me about yourself", who: "Me")
            check("my voice answers when the option is on", vm.autoAnswerCountdown != nil)
            await sleep(1.4); await waitAnswered(base + 1)
            check("and it answered", vm.qaHistory.count == base + 1)
            // 7. Cancel and no-wait
            say("What is a promise in JavaScript")
            vm.cancelAutoAnswer()
            await sleep(1.4)
            check("Cancel stops the answer", vm.qaHistory.count == base + 1)
            vm.autoAnswerDelay = 0
            say("What is a promise in JavaScript")
            check("delay 0 answers immediately", vm.qaHistory.count == base + 2)
            vm.isRecording = false
            print(ok ? "ALL PASS" : "SOME FAILED"); exit(ok ? 0 : 1)
        }
        RunLoop.main.run(); exit(0)
    }

    /// WhoKnows --clipboard-test: only copies made after the session start are read
    @MainActor static func clipboardTest() -> Never {
        let pb = NSPasteboard.general
        let saved = pb.string(forType: .string)
        var ok = true
        func check(_ l: String, _ c: Bool) { print((c ? "PASS " : "FAIL ") + l); ok = ok && c }
        pb.clearContents(); pb.setString("copied BEFORE the session", forType: .string)
        ClipboardWatcher.shared.beginSession()
        check("old clipboard is ignored", ClipboardWatcher.shared.copiedThisSession() == nil)
        pb.clearContents(); pb.setString("function add(a, b) { return a - b }", forType: .string)
        if case .text(let s)? = ClipboardWatcher.shared.copiedThisSession() { check("new copy is read", s.contains("a - b")) }
        else { check("new copy is read", false) }
        pb.clearContents(); pb.setString("Who Knows answer", forType: .string); ClipboardWatcher.shared.markOwnCopy()
        check("our own Copy button is ignored", ClipboardWatcher.shared.copiedThisSession() == nil)
        pb.clearContents(); if let saved { pb.setString(saved, forType: .string) }   // restore
        print(ok ? "ALL PASS" : "SOME FAILED"); exit(ok ? 0 : 1)
    }
}

@available(macOS 14.2, *)
extension SelfTest {
    /// WhoKnows --screen-probe: ask ScreenCaptureKit directly, ignoring the quick preflight check
    static func screenProbe() -> Never {
        print("preflight: \(CGPreflightScreenCaptureAccess())")
        Task {
            do {
                let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                print("ScreenCaptureKit OK: \(c.displays.count) display(s)")
            } catch {
                let e = error as NSError
                print("ScreenCaptureKit refused: \(e.domain) \(e.code) \(e.localizedDescription)")
            }
            exit(0)
        }
        RunLoop.main.run(); exit(0)
    }
}
