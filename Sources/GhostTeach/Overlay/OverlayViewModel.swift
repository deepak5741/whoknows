import SwiftUI
import Foundation
import AppKit

// ─────────────────────────────────────────────
// Dialogue Item — one transcribed utterance
// ─────────────────────────────────────────────
public struct DialogueItem: Identifiable, Equatable {
    /// One utterance inside a block. Kept in speaking order and updated in place,
    /// so a partial or final can arrive in any order without breaking the block.
    public struct Part: Equatable {
        public let utteranceID: UUID
        public var text: String
        public var isFinal: Bool
        public let startedAt: Date      // when this utterance began
        public var updatedAt: Date      // last time its text changed
    }

    public let id = UUID()
    public var speaker: String // "Me" or "Others"
    public var parts: [Part] = []
    public let timestamp: Date
    public let formattedTime: String
    public var lastUpdate: Date = Date()
    /// Open = still collecting this speaker's words for the current round.
    /// Everything a speaker says keeps going into their open block until the
    /// transcript is sent to the AI (⌘K / Ask); then blocks are sealed.
    public var isOpen: Bool = true

    public var text: String { parts.map(\.text).filter { !$0.isEmpty }.joined(separator: " ") }
    public var isPartial: Bool { parts.contains { !$0.isFinal } }
    public func contains(_ id: UUID) -> Bool { parts.contains { $0.utteranceID == id } }

    public init(speaker: String, timestamp: Date = Date()) {
        self.speaker = speaker
        self.timestamp = timestamp
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        self.formattedTime = formatter.string(from: timestamp)
    }
}

// ─────────────────────────────────────────────
// Q&A Entry — one question and its AI answer
// ─────────────────────────────────────────────
public struct QAEntry: Identifiable, Equatable {
    public let id = UUID()
    public var question: String
    public var sessionTime: String          // "03:17" into the session
    public var answer: AnswerModel?
    public var isLoading: Bool
    public var refinement: String = "standard"
    /// Screenshot / copied image this answer is about (kept for Shorter, Deeper…)
    public var attachment: TeachingBrain.Attachment? = nil
}

// ─────────────────────────────────────────────
// Who Knows Master View Model
// Dual-pipeline Whisper orchestrator + Q&A history
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@MainActor
public class OverlayViewModel: ObservableObject {

    // ── Transcript ──
    @Published public var dialogueList: [DialogueItem] = []
    private let maxDialogueItems = 300

    // ── Q&A history ──
    @Published public var qaHistory: [QAEntry] = []
    @Published public var selectedIndex: Int = 0

    // ── Audio meters & session ──
    @Published public var micLevel: Float = 0.0
    @Published public var systemAudioLevel: Float = 0.0
    @Published public var isRecording: Bool = false
    @Published public var isMuted: Bool = false
    @Published public var isOthersMuted: Bool = false
    @Published public var sessionDuration: TimeInterval = 0
    @Published public var statusMessage: String? = nil

    // ── UI state ──
    @Published public var userInputText: String = ""
    @Published public var isFocusMode: Bool = false
    @Published public var showSettings: Bool = false
    @Published public var showHistory: Bool = false
    @Published public var showTranscript: Bool = false
    @Published public var isCollapsed: Bool = false
    @Published public var isGhostMode: Bool = true

    @Published public var isDarkTheme: Bool = true {
        didSet { UserDefaults.standard.set(isDarkTheme, forKey: "wk.darkTheme") }
    }
    @Published public var transparencyPercent: Double = 10.0 {
        didSet { UserDefaults.standard.set(transparencyPercent, forKey: "wk.transparency") }
    }
    /// FEATURE (requested): option to hide the live transcript from the UI.
    /// WHY:  some users find the scrolling "You / Them" text distracting, or don't want it
    ///       visible on screen at all during a call.
    /// HOW:  only the transcript VIEWS are hidden (LiveRoundView in both layouts).
    ///       Listening, transcription, ⌘K answers and auto-answer keep working, because
    ///       they read vm.liveRound / dialogueList, which are still filled.
    ///       Saved in UserDefaults "wk.showTranscript"; default OFF — the transcript stays hidden
    ///       until the user turns it on in Settings (they asked for it to be hidden by default).
    @Published public var showLiveTranscript: Bool = false {
        didSet { UserDefaults.standard.set(showLiveTranscript, forKey: "wk.showTranscript") }
    }

    @Published public var autoAnswer: Bool = false {
        didSet {
            UserDefaults.standard.set(autoAnswer, forKey: "wk.autoAnswer")
            if !autoAnswer { cancelAutoAnswer() }
        }
    }

    /// FEATURE: wait before auto-answering (a debounce, like the 5 s screenshot batch).
    /// ISSUE: auto-answer fired as soon as a sentence with "?" ended (about 0.5 s of silence), so a
    ///        question the interviewer was still finishing ("...when you? And also...") was answered
    ///        too early, or answered twice.
    /// CAUSE: there was no wait between "question heard" and "ask the AI".
    /// FIX/APPROACH: when a final sentence from "Others" contains "?", start a timer of
    ///        `autoAnswerDelay` seconds (user chooses 0–5, default 3). Any new words from "Others"
    ///        restart the timer, so the answer is generated only after they have been quiet for the
    ///        full delay. Asking by hand, ending the session or turning the toggle off cancels it.
    ///        0 = answer immediately (the old behaviour).
    @Published public var autoAnswerDelay: Double = 3 {
        didSet { UserDefaults.standard.set(autoAnswerDelay, forKey: "wk.autoAnswerDelay") }
    }
    /// Seconds left before the automatic answer (nil when nothing is pending), shown in the UI
    @Published public var autoAnswerCountdown: Int? = nil
    private var autoAnswerTimer: Timer?
    private var autoAnswerDeadline: Date?

    /// FEATURE: let auto-answer react to your own voice too (off by default, for testing without a call).
    /// WHY: in a real interview your own words must NOT trigger answers, so "Me" is ignored unless this is on.
    @Published public var autoAnswerOnMyVoice: Bool = false {
        didSet { UserDefaults.standard.set(autoAnswerOnMyVoice, forKey: "wk.autoAnswerOnMyVoice") }
    }
    private func autoAnswerHears(_ speaker: String) -> Bool { speaker == "Others" || (autoAnswerOnMyVoice && speaker == "Me") }

    /// A sentence that asks for something: has a "?", starts with a question word or an aux verb
    /// ("how does…", "can you…"), or is a request ("tell me about…", "explain…", "walk me through…").
    static func looksLikeQuestion(_ text: String) -> Bool {
        if text.contains("?") { return true }
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard t.split(separator: " ").count >= 3 else { return false }
        let pattern = "^(?:(?:so|okay|ok|and|now|alright|right)[, ]+)*(?:what|what's|whats|who|whom|whose|when|where|why|how|which|can|could|would|will|do|does|did|is|are|was|were|have|has|should|shall|tell|explain|describe|walk|give|show|talk|share|compare|define|name|list|write|implement|design|suggest|discuss|elaborate|let's|lets)\\b"
        return t.range(of: pattern, options: .regularExpression) != nil
    }

    private func scheduleAutoAnswer() {
        autoAnswerTimer?.invalidate()
        guard autoAnswerDelay > 0 else { autoAnswerFire(); return }
        autoAnswerDeadline = Date().addingTimeInterval(autoAnswerDelay)
        autoAnswerCountdown = Int(autoAnswerDelay.rounded(.up))
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, let end = self.autoAnswerDeadline else { return }
                let left = end.timeIntervalSinceNow
                if left <= 0 { self.autoAnswerFire() } else { self.autoAnswerCountdown = Int(left.rounded(.up)) }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        autoAnswerTimer = t
    }

    /// Normalised text of the last question answered automatically (to never answer the same words twice)
    private var lastAutoAnswered: (text: String, at: Date)?

    private func autoAnswerFire() {
        cancelAutoAnswer()
        // Only answer words from an open round of someone we listen to
        guard let block = dialogueList.last(where: { $0.isOpen && autoAnswerHears($0.speaker) }) else { return }
        let key = block.text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
        guard !key.isEmpty else { return }
        if let last = lastAutoAnswered, last.text == key, Date().timeIntervalSince(last.at) < 90 { return }
        // A previous answer is still being written: don't stack a second one on top of it
        if qaHistory.last?.isLoading == true { return }
        lastAutoAnswered = (key, Date())
        requestWhatShouldISay()
    }

    func cancelAutoAnswer() {
        autoAnswerTimer?.invalidate(); autoAnswerTimer = nil
        autoAnswerDeadline = nil
        if autoAnswerCountdown != nil { autoAnswerCountdown = nil }
    }
    @Published public var answerLength: String = "Medium" {
        didSet {
            teachingBrain.answerLength = answerLength
            UserDefaults.standard.set(answerLength, forKey: "wk.answerLength")
        }
    }
    @Published public var subject: String = "General" {
        didSet {
            teachingBrain.currentSubject = subject
            UserDefaults.standard.set(subject, forKey: "wk.subject")
        }
    }
    @Published public var apiKeyDraft: String = ""
    @Published public var claudeKeyDraft: String = ""
    // FEATURE: Gemini / Claude / Auto choice (see TeachingBrain.Provider). Mirrors the brain's saved value.
    @Published public var provider: TeachingBrain.Provider = .auto {
        didSet { teachingBrain.provider = provider }
    }
    @Published public var claudeModel: String = "claude-sonnet-5-5" {
        didSet { teachingBrain.claudeModel = claudeModel }
    }
    /// Compact = small control bar + drop-down glass panel; Full = card layout with sidebar
    @Published public var isCompactStyle: Bool = true {
        didSet { UserDefaults.standard.set(isCompactStyle, forKey: "wk.compactStyle") }
    }

    // ── Window callbacks (set by OverlayWindowController) ──
    public var onFocusWindow: (() -> Void)?
    public var onToggleGhostMode: ((Bool) -> Void)?
    public var onCollapseChanged: ((Bool) -> Void)?
    public var onClose: (() -> Void)?
    public var onStyleChanged: ((Bool) -> Void)?

    // ── Engines ──
    public let micEngine = MicStreamCaptureEngine()
    public let systemEngine = SystemStreamCaptureEngine()
    public let whisperEngine = WhisperTranscriptionEngine()
    public let teachingBrain = TeachingBrain()

    private var sessionTimer: Timer?

    public init() {
        let d = UserDefaults.standard
        if d.object(forKey: "wk.darkTheme") != nil { isDarkTheme = d.bool(forKey: "wk.darkTheme") }
        if d.object(forKey: "wk.transparency") != nil { transparencyPercent = d.double(forKey: "wk.transparency") }
        autoAnswer = d.bool(forKey: "wk.autoAnswer")
        autoAnswerOnMyVoice = d.bool(forKey: "wk.autoAnswerOnMyVoice")
        if d.object(forKey: "wk.autoAnswerDelay") != nil { autoAnswerDelay = min(5, max(0, d.double(forKey: "wk.autoAnswerDelay"))) }
        if d.object(forKey: "wk.showTranscript") != nil { showLiveTranscript = d.bool(forKey: "wk.showTranscript") }
        if let len = d.string(forKey: "wk.answerLength") { answerLength = len }
        if let sub = d.string(forKey: "wk.subject") { subject = sub }
        if d.object(forKey: "wk.compactStyle") != nil { isCompactStyle = d.bool(forKey: "wk.compactStyle") }
        teachingBrain.answerLength = answerLength
        teachingBrain.currentSubject = subject
        apiKeyDraft = teachingBrain.geminiAPIKey
        claudeKeyDraft = teachingBrain.claudeAPIKey
        provider = teachingBrain.provider
        claudeModel = teachingBrain.claudeModel
        setupDualPipelines()
    }

    // MARK: - Derived

    public var hasAPIKey: Bool { teachingBrain.hasAnyKey }

    public var selectedEntry: QAEntry? {
        guard qaHistory.indices.contains(selectedIndex) else { return nil }
        return qaHistory[selectedIndex]
    }

    public var isOnLatest: Bool { selectedIndex == qaHistory.count - 1 }

    public var formattedDuration: String {
        let minutes = (Int(sessionDuration) % 3600) / 60
        let seconds = Int(sessionDuration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public var lastOthersLine: String? {
        dialogueList.last(where: { $0.speaker == "Others" })?.text
    }

    public var lastLine: DialogueItem? { dialogueList.last }

    /// One piece of the live transcript (one utterance)
    public struct LivePiece: Identifiable {
        public let id: UUID
        public let speaker: String
        public let text: String
        public let isFinal: Bool
        public let at: Date
    }

    /// Everything said since the last time you asked the AI — both speakers,
    /// in speaking order. This is the single live block shown in the overlay;
    /// it empties when you press Assist / ⌘K.
    public var liveRound: [LivePiece] {
        dialogueList.filter(\.isOpen)
            .flatMap { b in b.parts.map { LivePiece(id: $0.utteranceID, speaker: b.speaker, text: $0.text, isFinal: $0.isFinal, at: $0.startedAt) } }
            .filter { !$0.text.isEmpty }
            .sorted { $0.at < $1.at }
    }

    // FEATURE: "listening" indicator while someone is speaking.
    // WHY: with the transcript hidden by default nothing on screen moved while a question was being
    //      asked, so it looked like the app was idle. An animated wave now shows who is being heard.
    // HOW: the audio-level callbacks call noteSpeaking(); a level above the same threshold the level
    //      meter uses sets `speakingWho`, and it clears 0.8 s after the last loud moment (so it doesn't
    //      flicker between words).
    @Published public var speakingWho: String? = nil
    private var speakingClear: DispatchWorkItem?
    func noteSpeaking(_ who: String, level: Float) {
        guard isRecording, level > 0.04 else { return }
        if speakingWho != who { speakingWho = who }
        speakingClear?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.speakingWho = nil }
        speakingClear = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    // MARK: - Pipelines

    private func setupDualPipelines() {
        micEngine.onMicLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.micLevel = self.isMuted ? 0.0 : level
                if !self.isMuted { self.noteSpeaking("Me", level: level) }
            }
        }
        micEngine.onSegment = { [weak self] seg in
            Task { @MainActor in
                guard let self, !self.isMuted else { return }
                self.whisperEngine.transcribe(samples: seg.samples16k, speaker: "Me", utteranceID: seg.utteranceID,
                                              isFinal: seg.isFinal, timestamp: seg.startedAt,
                                              prompt: self.whisperPrompt(for: "Me"))
            }
        }

        systemEngine.onSystemAudioLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.systemAudioLevel = self.isOthersMuted ? 0.0 : level
                if !self.isOthersMuted { self.noteSpeaking("Others", level: level) }
            }
        }
        systemEngine.onSegment = { [weak self] seg in
            Task { @MainActor in
                guard let self, !self.isOthersMuted else { return }
                self.whisperEngine.transcribe(samples: seg.samples16k, speaker: "Others", utteranceID: seg.utteranceID,
                                              isFinal: seg.isFinal, timestamp: seg.startedAt,
                                              prompt: self.whisperPrompt(for: "Others"))
            }
        }
        micEngine.onError = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }
        systemEngine.onError = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }

        whisperEngine.onResult = { [weak self] r in
            Task { @MainActor in self?.applyTranscript(r) }
        }
    }

    // MARK: - Transcript model
    //
    // • One line per speaker *turn*: consecutive utterances from the same speaker
    //   (gap < 2.5 s, nobody else in between) are joined, so a long answer that the
    //   segmenter split into pieces reads as one line.
    // • A partial never overwrites a final (results can arrive out of order).
    // • "Me" lines that repeat what "Others" just said are dropped — that's the
    //   meeting audio leaking into the mic when you're on speakers.
    // • Results from a previous session are ignored.

    var sessionStartedAt = Date.distantPast
    /// Dev only: WK_LOG_TRANSCRIPT=1 prints final transcripts
    private static let logTranscripts = ProcessInfo.processInfo.environment["WK_LOG_TRANSCRIPT"] == "1"

    /// Last words of the speaker's current turn, given to Whisper as context
    private func whisperPrompt(for speaker: String) -> String? {
        let block = dialogueList.last(where: { $0.speaker == speaker && $0.isOpen })
        let context = block.flatMap { Date().timeIntervalSince($0.lastUpdate) < 5 ? $0.text : nil }
        return WhisperTranscriptionEngine.prompt(context: context)
    }

    private func words(_ s: String) -> Set<String> {
        Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 })
    }

    /// True when `text`, spoken starting at `time`, is mostly words "Others" were saying
    /// *at the same moment* (echo is simultaneous; repeating a question later is not echo)
    private func isEcho(_ text: String, at time: Date) -> Bool {
        let mine = words(text)
        guard mine.count >= 2 else { return false }
        let theirs = dialogueList.filter { $0.speaker == "Others" }.flatMap(\.parts)
            .filter { time >= $0.startedAt.addingTimeInterval(-2) && time <= $0.updatedAt.addingTimeInterval(2) }
            .reduce(into: Set<String>()) { $0.formUnion(words($1.text)) }
        guard !theirs.isEmpty else { return false }
        return Double(mine.intersection(theirs).count) / Double(mine.count) >= 0.6
    }

    func applyTranscript(_ r: WhisperTranscriptionEngine.Result) {
        if Self.logTranscripts, r.isFinal { print("📝 \(r.speaker): \(r.text)") }
        guard r.timestamp >= sessionStartedAt else { return }   // stale result from an older session
        let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()

        // Debounce: the other person is still talking, so restart the wait before auto-answering
        if autoAnswerDeadline != nil, autoAnswerHears(r.speaker), !text.isEmpty { scheduleAutoAnswer() }

        // Echo guard (speaker bleed into the mic)
        if r.speaker == "Me", !text.isEmpty, isEcho(text, at: r.timestamp) {
            if let i = dialogueList.lastIndex(where: { $0.contains(r.utteranceID) }) { removePart(r.utteranceID, from: i) }
            return
        }

        if let i = dialogueList.lastIndex(where: { $0.contains(r.utteranceID) }),
           let p = dialogueList[i].parts.firstIndex(where: { $0.utteranceID == r.utteranceID }) {
            // This utterance is already in a block (possibly sealed since): update in place
            if !r.isFinal && dialogueList[i].parts[p].isFinal { return }   // late partial after final
            if text.isEmpty {
                if r.isFinal { removePart(r.utteranceID, from: i) }      // turned out to be noise
                return
            }
            dialogueList[i].parts[p].text = text
            dialogueList[i].parts[p].isFinal = r.isFinal
            dialogueList[i].parts[p].updatedAt = now
            dialogueList[i].lastUpdate = now
        } else {
            guard !text.isEmpty else { return }
            let part = DialogueItem.Part(utteranceID: r.utteranceID, text: text, isFinal: r.isFinal,
                                         startedAt: r.timestamp, updatedAt: now)
            if let open = dialogueList.lastIndex(where: { $0.speaker == r.speaker && $0.isOpen }) {
                // Keep growing this speaker's open block, even if the other person
                // spoke in between — no new line until the round is sent to the AI.
                dialogueList[open].parts.append(part)
                dialogueList[open].lastUpdate = now
            } else {
                var item = DialogueItem(speaker: r.speaker, timestamp: r.timestamp)
                item.parts = [part]
                item.lastUpdate = now
                dialogueList.append(item)
                if dialogueList.count > maxDialogueItems {
                    dialogueList.removeFirst(dialogueList.count - maxDialogueItems)
                }
            }
        }

        // When "Others" finishes a sentence, remove "Me" parts that just echoed it
        if r.isFinal, r.speaker == "Others" {
            let echoes = dialogueList.filter { $0.speaker == "Me" }.flatMap(\.parts)
                .filter { now.timeIntervalSince($0.updatedAt) < 15 && isEcho($0.text, at: $0.startedAt) }
                .map(\.utteranceID)
            for id in echoes {
                if let j = dialogueList.lastIndex(where: { $0.contains(id) }) { removePart(id, from: j) }
            }
        }

        // ISSUE: speaking into the mic never produced an automatic answer (only the button / shortcut did).
        // CAUSE: (1) auto-answer only listened to "Others" (call audio), and your own mic is "Me";
        //        (2) it needed a literal "?" in the transcript, but speech-to-text often leaves it out
        //        ("tell me about yourself", "how does a closure work" have no question mark).
        // FIX: (1) new setting "Also answer when I ask" (autoAnswerOnMyVoice) for testing with your own voice;
        //      (2) looksLikeQuestion() also accepts question words and requests ("tell me", "explain", ...).
        // ISSUE: enabling auto-answer produced TWO answers for one question.
        // CAUSE: a final transcript can arrive again after its round was already answered and sealed
        //        (late re-delivery of a split/updated utterance). It still looked like a question, so a
        //        second countdown started and asked the AI again (with no open words, or the same ones).
        // FIX: only start the wait for words that are still in an OPEN round, and at fire time skip it
        //      if there is nothing new to answer (autoAnswerFire checks the open round + last question).
        if r.isFinal, autoAnswer, autoAnswerHears(r.speaker), Self.looksLikeQuestion(text),
           dialogueList.last(where: { $0.contains(r.utteranceID) })?.isOpen == true {
            scheduleAutoAnswer()   // waits autoAnswerDelay seconds of quiet, then answers
        }
    }

    /// Remove one utterance from block i; drop the block if it becomes empty
    private func removePart(_ id: UUID, from i: Int) {
        guard dialogueList.indices.contains(i) else { return }
        dialogueList[i].parts.removeAll { $0.utteranceID == id }
        if dialogueList[i].parts.isEmpty { dialogueList.remove(at: i) }
    }

    // MARK: - Asking

    /// ⌘K — answer the latest question from the other person
    public func requestWhatShouldISay() {
        let question = detectLatestQuestion()
        ask(question)
    }

    // MARK: - Screen + clipboard (only on the user's shortcut)

    /// What the other person just asked, or a sensible default
    private func currentAsk(default fallback: String) -> String {
        let q = detectLatestQuestion()
        return q == "What should I say next?" ? fallback : q
    }

    // ── Read screen: debounced batch ──
    // Like a JS debounce: each screenshot (shortcut or button) is added to a batch and restarts a
    // 5-second timer. When the timer runs out, all screenshots in the batch go to the AI together
    // as one context. The batch is then emptied, so the next screenshot starts a fresh context.

    public enum ScreenMode: String, CaseIterable, Identifiable {
        case general = "screen", bug = "screen-bug", review = "screen-review", optimize = "screen-optimize", explain = "screen-explain"
        public var id: String { rawValue }
        public var label: String {
            switch self { case .general: return "Read screen"; case .bug: return "Find bug"; case .review: return "Review"
            case .optimize: return "Optimize"; case .explain: return "Explain" }
        }
        public var icon: String {
            switch self { case .general: return "macwindow"; case .bug: return "ladybug"; case .review: return "checklist"
            case .optimize: return "bolt"; case .explain: return "text.magnifyingglass" }
        }
        var question: String {
            switch self {
            case .general: return "What's on the screen? Find the issue or explain what matters."
            case .bug: return "Find the bug in this code."
            case .review: return "Review this code."
            case .optimize: return "Optimize this code."
            case .explain: return "Explain this code."
            }
        }
        var shortcut: ShortcutAction {
            switch self { case .general: return .readScreen; case .bug: return .screenBug; case .review: return .screenReview
            case .optimize: return .screenOptimize; case .explain: return .screenExplain }
        }
    }

    public static let screenDebounceSeconds = 5
    /// Screenshots waiting in the current batch
    @Published public private(set) var pendingShots = 0
    /// Seconds left before the batch is answered (0 = no batch)
    @Published public private(set) var shotCountdown = 0
    /// What the batch will be answered as; a specific job (Find bug…) wins over plain Read screen
    @Published public private(set) var pendingMode: ScreenMode = .general
    private var shots: [Data] = []
    private var shotTimer: Task<Void, Never>?

    /// Take one silent screenshot and add it to the batch (restarts the 5-second timer)
    public func askAboutScreen(_ mode: ScreenMode = .general) {
        guard ScreenReader.hasPermission else {
            statusMessage = "Screen reading is off. Turn on Who Knows in \(ScreenPermission.path), then reopen the app. Already on? Open Settings › Screen & clipboard and click Fix permission."
            if isCollapsed { toggleCollapsed() }
            return
        }
        if mode != .general || shots.isEmpty { pendingMode = mode }
        Task {
            switch await ScreenReader.capture() {
            case .success(let jpeg):
                shots.append(jpeg)
                pendingShots = shots.count
                restartShotTimer()
            case .failure(.noPermission):
                statusMessage = "Screen reading is off. Turn on Who Knows in \(ScreenPermission.path), then reopen the app."
            case .failure(let e):
                statusMessage = "Couldn't read the screen (\(e))."
            }
        }
    }

    /// Change what the waiting batch will be answered as, without taking another screenshot
    public func setScreenMode(_ mode: ScreenMode) { pendingMode = mode }

    /// Answer the batch right away
    public func sendScreenshotsNow() { shotTimer?.cancel(); sendShots() }

    /// Dev snapshots only: show a waiting batch without capturing
    func previewScreenBatch(_ count: Int, _ mode: ScreenMode, countdown: Int) {
        pendingShots = count; pendingMode = mode; shotCountdown = countdown
    }

    /// Throw the batch away
    public func discardScreenshots() {
        shotTimer?.cancel(); shotTimer = nil
        shots = []; pendingShots = 0; shotCountdown = 0; pendingMode = .general
    }

    private func restartShotTimer() {
        shotTimer?.cancel()
        shotCountdown = Self.screenDebounceSeconds
        shotTimer = Task { @MainActor [weak self] in
            for left in stride(from: Self.screenDebounceSeconds, to: 0, by: -1) {
                self?.shotCountdown = left
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            self?.sendShots()
        }
    }

    private func sendShots() {
        guard let first = shots.first else { return }
        let extra = Array(shots.dropFirst())
        let mode = pendingMode
        // Empty the batch: the next screenshot starts a new context
        shots = []; pendingShots = 0; shotCountdown = 0; pendingMode = .general; shotTimer = nil
        let question = mode == .general ? currentAsk(default: mode.question) : mode.question
        ask(question, refinement: mode.rawValue, attachment: .init(data: first, mimeType: "image/jpeg", extra: extra))
    }

    /// Answer about what the user copied during this session (text or image)
    public func askAboutClipboard() {
        guard let copied = ClipboardWatcher.shared.copiedThisSession() else {
            statusMessage = "Nothing copied yet in this session. Copy the code or text, then press \(keyLabel(.askClipboard).isEmpty ? "the Copied button" : keyLabel(.askClipboard))."
            if isCollapsed { toggleCollapsed() }
            return
        }
        let asked = currentAsk(default: "")
        switch copied {
        case .text(let text):
            let q = "Copied during the call:\n\"\"\"\n\(text)\n\"\"\"" + (asked.isEmpty ? "" : "\n\nWhat they asked: \(asked)")
            ask(q, refinement: "clipboard")
        case .image(let jpeg):
            ask(asked.isEmpty ? "What does this copied image show? Find the issue or explain what matters." : asked,
                refinement: "clipboard", attachment: .init(data: jpeg, mimeType: "image/jpeg"))
        }
    }

    /// Close the current round: the open blocks become history and the next words
    /// from either speaker start fresh blocks.
    private func sealOpenBlocks() {
        for i in dialogueList.indices where dialogueList[i].isOpen { dialogueList[i].isOpen = false }
    }

    /// Footer input — ask a typed question (empty input = ⌘K behaviour)
    public func submitCustomQuery() {
        let query = userInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        userInputText = ""
        if query.isEmpty {
            requestWhatShouldISay()
        } else {
            ask(query)
        }
    }

    /// Ask the likely follow-up of the current answer as a new question
    public func prepFollowUp() {
        guard let follow = selectedEntry?.answer?.likelyFollowUp, !follow.isEmpty else { return }
        ask(follow)
    }

    /// Re-answer the selected question with a refinement ("shorter", "example", "deeper", "code")
    public func refine(_ refinement: String) {
        guard qaHistory.indices.contains(selectedIndex) else { return }
        let index = selectedIndex
        qaHistory[index].isLoading = true
        qaHistory[index].refinement = refinement
        let question = qaHistory[index].question
        let attachment = qaHistory[index].attachment
        let context = transcriptContext()
        let id = qaHistory[index].id
        Task {
            teachingBrain.sessionContext = SessionContext.shared.promptBlock
            let answer = await teachingBrain.getStructuredAnswer(question: question, context: context, refinement: refinement,
                                                                 attachment: attachment)
            if let i = qaHistory.firstIndex(where: { $0.id == id }) {
                qaHistory[i].answer = answer
                qaHistory[i].isLoading = false
            }
            reportAIError()
        }
    }

    /// Summarise the call so far
    public func recap() {
        ask("Recap the conversation so far: what has been asked, what I answered, and what I should say next.")
    }

    /// Show why Gemini failed instead of silently showing the offline answer
    private func reportAIError() {
        if hasAPIKey, let err = teachingBrain.lastError {
            statusMessage = "\(err). Showing an offline answer — press regenerate to retry."
        } else if statusMessage?.contains("offline answer") == true {
            statusMessage = nil
        }
    }

    public var aiModelName: String? { teachingBrain.activeModel }

    public func regenerate() { refine(selectedEntry?.refinement ?? "standard") }

    func ask(_ question: String, refinement: String = "standard", attachment: TeachingBrain.Attachment? = nil) {
        defer { sealOpenBlocks() }
        cancelAutoAnswer()   // asked by hand (or by the timer itself): nothing left to wait for
        showSettings = false
        showHistory = false
        var entry = QAEntry(question: question, sessionTime: formattedDuration, answer: nil, isLoading: true,
                            refinement: refinement, attachment: attachment)
        if !isRecording { entry.sessionTime = "--:--" }
        qaHistory.append(entry)
        selectedIndex = qaHistory.count - 1
        if isCollapsed { toggleCollapsed() }

        let context = transcriptContext()
        let id = entry.id
        Task {
            teachingBrain.sessionContext = SessionContext.shared.promptBlock
            let answer = await teachingBrain.getStructuredAnswer(question: question, context: context,
                                                                 refinement: refinement, attachment: attachment)
            if let i = qaHistory.firstIndex(where: { $0.id == id }) {
                qaHistory[i].answer = answer
                qaHistory[i].isLoading = false
            }
            reportAIError()
        }
    }

    /// The question is everything the other person said in the current round
    /// (their open block). Falls back to their last block, then to my last block.
    private func detectLatestQuestion() -> String {
        // Only the current round — never re-send something that was already asked
        let block = dialogueList.last(where: { $0.speaker == "Others" && $0.isOpen })
            ?? dialogueList.last(where: { $0.speaker == "Me" && $0.isOpen })
        guard let text = block?.text.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return "What should I say next?"
        }
        // Very long rounds: keep the most recent part, cut at a sentence start
        guard text.count > 700 else { return text }
        let tail = String(text.suffix(700))
        if let dot = tail.firstIndex(where: { ".?!".contains($0) }) {
            return tail[tail.index(after: dot)...].trimmingCharacters(in: .whitespaces)
        }
        return tail
    }

    private func transcriptContext() -> String {
        dialogueList.suffix(30).map { "\($0.speaker): \($0.text)" }.joined(separator: "\n")
    }

    // MARK: - History navigation

    public func selectPrevious() { if selectedIndex > 0 { selectedIndex -= 1 } }
    public func selectNext() { if selectedIndex < qaHistory.count - 1 { selectedIndex += 1 } }
    public func selectLatest() { if !qaHistory.isEmpty { selectedIndex = qaHistory.count - 1 } }
    public func select(_ id: UUID) {
        if let i = qaHistory.firstIndex(where: { $0.id == id }) {
            selectedIndex = i
            showHistory = false
        }
    }

    public func copySelectedAnswer() {
        guard let a = selectedEntry?.answer else { return }
        let text = ([a.sayThis] + a.keyPoints + (a.code.isEmpty ? [] : ["", a.code])).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ClipboardWatcher.shared.markOwnCopy()
    }

    // MARK: - Settings

    @Published public var apiKeyStatus: String? = nil
    @Published public var apiKeyChecking = false

    public func pasteAPIKey() {
        guard let s = NSPasteboard.general.string(forType: .string) else {
            apiKeyStatus = "Clipboard is empty"; return
        }
        apiKeyDraft = s.trimmingCharacters(in: .whitespacesAndNewlines)
        saveAPIKey()
    }

    public func saveAPIKey() {
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        apiKeyDraft = key
        teachingBrain.saveAPIKey(key)
        objectWillChange.send()
        guard !key.isEmpty else { apiKeyStatus = "Key removed"; return }
        apiKeyChecking = true
        apiKeyStatus = nil
        Task {
            let problem = await teachingBrain.validateKey(key)
            apiKeyChecking = false
            apiKeyStatus = problem ?? "Saved and verified"
        }
    }

    // ── Claude key (same flow as the Gemini key) ──
    @Published public var claudeKeyStatus: String? = nil
    @Published public var claudeKeyChecking = false

    public func pasteClaudeKey() {
        guard let s = NSPasteboard.general.string(forType: .string) else { claudeKeyStatus = "Clipboard is empty"; return }
        claudeKeyDraft = s.trimmingCharacters(in: .whitespacesAndNewlines)
        saveClaudeKey()
    }

    public func saveClaudeKey() {
        let key = claudeKeyDraft.replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        claudeKeyDraft = key
        teachingBrain.saveClaudeKey(key)
        objectWillChange.send()
        guard !key.isEmpty else { claudeKeyStatus = "Key removed"; return }
        claudeKeyChecking = true
        claudeKeyStatus = nil
        Task {
            let problem = await teachingBrain.validateClaudeKey(key)
            claudeKeyChecking = false
            claudeKeyStatus = problem ?? "Saved and verified"
        }
    }

    // MARK: - Mute

    public func toggleMute() {
        isMuted.toggle()
        if isMuted { micLevel = 0.0 }
    }

    public func toggleOthersMute() {
        isOthersMuted.toggle()
        if isOthersMuted { systemAudioLevel = 0.0 }
    }

    // MARK: - Session

    public func startSession() {
        guard !isRecording else { return }
        isRecording = true
        isMuted = false
        sessionDuration = 0
        statusMessage = nil
        dialogueList.removeAll()
        sessionStartedAt = Date()

        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sessionDuration += 1 }
        }

        do {
            try micEngine.start()
        } catch {
            print("⚠️ MicStream start failed: \(error)")
            statusMessage = "Microphone unavailable: \(error.localizedDescription)"
        }

        do {
            try systemEngine.start()
        } catch {
            print("⚠️ SystemStream start failed: \(error)")
            statusMessage = error.localizedDescription
        }
    }

    public func stopSession() {
        guard isRecording else { return }
        isRecording = false
        sessionTimer?.invalidate()
        sessionTimer = nil
        micEngine.stop()
        systemEngine.stop()
        micLevel = 0.0
        systemAudioLevel = 0.0
    }

    public func toggleRecording() {
        isRecording ? stopSession() : startSession()
    }

    // MARK: - Export

    public func exportTranscript() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fileName = "Who_Knows_Session_\(Int(Date().timeIntervalSince1970)).md"
        let fileURL = home.appendingPathComponent("Desktop/\(fileName)")

        var md = "# Who Knows — Session notes\n\n"
        md += "**Date:** \(Date().formatted())\n"
        md += "**Duration:** \(formattedDuration)\n\n"

        if !qaHistory.isEmpty {
            md += "## Questions\n\n"
            for qa in qaHistory {
                md += "### \(qa.sessionTime) — \(qa.question)\n\n"
                if let a = qa.answer {
                    md += "**Say this:** \(a.sayThis)\n\n"
                    for p in a.keyPoints { md += "- \(p)\n" }
                    if !a.likelyFollowUp.isEmpty { md += "\n*Likely follow-up:* \(a.likelyFollowUp)\n" }
                    md += "\n"
                }
            }
        }

        md += "## Transcript\n\n"
        for item in dialogueList {
            md += "- `\(item.formattedTime)` **\(item.speaker)**: \(item.text)\n"
        }

        try? md.write(to: fileURL, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    // MARK: - Window state

    public func toggleCollapsed() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            isCollapsed.toggle()
        }
        onCollapseChanged?(isCollapsed)
    }

    public func toggleGhostMode() {
        isGhostMode.toggle()
        onToggleGhostMode?(isGhostMode)
    }

    public func toggleFocusMode() {
        withAnimation(.easeInOut(duration: 0.25)) { isFocusMode.toggle() }
        if isFocusMode { onFocusWindow?() }
    }

    public func toggleTheme() {
        withAnimation(.easeInOut(duration: 0.2)) { isDarkTheme.toggle() }
    }

    public func setCompactStyle(_ compact: Bool) {
        guard compact != isCompactStyle else { return }
        if compact { showSettings = false; showHistory = false }
        isCompactStyle = compact
        onStyleChanged?(compact)
    }

    /// Open settings (settings live in the full layout)
    // MARK: - Session context (resume, role, notes)

    /// Shown on every launch so the user can add context for this session
    @Published public var showSessionSetup = true

    public func openSessionSetup() {
        if isCollapsed { toggleCollapsed() }
        showSettings = false
        showHistory = false
        showSessionSetup = true
    }

    public func closeSessionSetup() {
        showSessionSetup = false
        ClipboardWatcher.shared.beginSession()   // only copies from now on can be read
    }

    /// End this call: stop listening, clear answers + transcript, back to the setup
    /// screen for the next session (files stay listed there so they can be reused or cleared).
    public func endSession() {
        cancelAutoAnswer()
        stopSession()
        qaHistory.removeAll()
        selectedIndex = 0
        dialogueList.removeAll()
        userInputText = ""
        statusMessage = nil
        sessionDuration = 0
        isMuted = false
        isOthersMuted = false
        showSettings = false
        showHistory = false
        if isCollapsed { toggleCollapsed() }
        showSessionSetup = true
    }

    public func openSettings() {
        setCompactStyle(false)
        if isCollapsed { toggleCollapsed() }
        showHistory = false
        showSessionSetup = false
        showSettings = true
    }

    public func close() { onClose?() }
}
