import SwiftUI
import Foundation
import AppKit

// ─────────────────────────────────────────────
// Dialogue Item — one transcribed utterance
// ─────────────────────────────────────────────
public struct DialogueItem: Identifiable, Equatable {
    public let id = UUID()
    public var speaker: String // "Me" or "Others"
    public var text: String
    public let timestamp: Date
    public let formattedTime: String
    public var utteranceID: UUID?
    public var isPartial: Bool = false

    public init(speaker: String, text: String, timestamp: Date = Date(), utteranceID: UUID? = nil, isPartial: Bool = false) {
        self.speaker = speaker
        self.text = text
        self.timestamp = timestamp
        self.utteranceID = utteranceID
        self.isPartial = isPartial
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
    @Published public var autoAnswer: Bool = false {
        didSet { UserDefaults.standard.set(autoAnswer, forKey: "wk.autoAnswer") }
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
        if let len = d.string(forKey: "wk.answerLength") { answerLength = len }
        if let sub = d.string(forKey: "wk.subject") { subject = sub }
        if d.object(forKey: "wk.compactStyle") != nil { isCompactStyle = d.bool(forKey: "wk.compactStyle") }
        teachingBrain.answerLength = answerLength
        teachingBrain.currentSubject = subject
        apiKeyDraft = teachingBrain.geminiAPIKey
        setupDualPipelines()
    }

    // MARK: - Derived

    public var hasAPIKey: Bool { !teachingBrain.geminiAPIKey.isEmpty }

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

    // MARK: - Pipelines

    private func setupDualPipelines() {
        micEngine.onMicLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.micLevel = self.isMuted ? 0.0 : level
            }
        }
        micEngine.onSegment = { [weak self] seg in
            Task { @MainActor in
                guard let self, !self.isMuted else { return }
                self.whisperEngine.transcribe(samples: seg.samples16k, speaker: "Me", utteranceID: seg.utteranceID,
                                              isFinal: seg.isFinal, timestamp: seg.startedAt)
            }
        }

        systemEngine.onSystemAudioLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.systemAudioLevel = self.isOthersMuted ? 0.0 : level
            }
        }
        systemEngine.onSegment = { [weak self] seg in
            Task { @MainActor in
                guard let self, !self.isOthersMuted else { return }
                self.whisperEngine.transcribe(samples: seg.samples16k, speaker: "Others", utteranceID: seg.utteranceID,
                                              isFinal: seg.isFinal, timestamp: seg.startedAt)
            }
        }
        systemEngine.onError = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }

        whisperEngine.onResult = { [weak self] r in
            Task { @MainActor in self?.applyTranscript(r) }
        }
    }

    /// Live partials update one line per utterance; the final result replaces it.
    private func applyTranscript(_ r: WhisperTranscriptionEngine.Result) {
        let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = dialogueList.lastIndex(where: { $0.utteranceID == r.utteranceID }) {
            if text.isEmpty {
                if r.isFinal { dialogueList.remove(at: i) }   // turned out to be noise
                return
            }
            dialogueList[i].text = text
            dialogueList[i].isPartial = !r.isFinal
        } else {
            guard !text.isEmpty else { return }
            dialogueList.append(DialogueItem(speaker: r.speaker, text: text, timestamp: r.timestamp,
                                             utteranceID: r.utteranceID, isPartial: !r.isFinal))
            if dialogueList.count > maxDialogueItems {
                dialogueList.removeFirst(dialogueList.count - maxDialogueItems)
            }
        }

        if r.isFinal, autoAnswer, r.speaker == "Others", text.contains("?") {
            requestWhatShouldISay()
        }
    }

    // MARK: - Asking

    /// ⌘K — answer the latest question from the other person
    public func requestWhatShouldISay() {
        let question = detectLatestQuestion()
        ask(question)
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
        let context = transcriptContext()
        let id = qaHistory[index].id
        Task {
            let answer = await teachingBrain.getStructuredAnswer(question: question, context: context, refinement: refinement)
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

    private func ask(_ question: String) {
        showSettings = false
        showHistory = false
        var entry = QAEntry(question: question, sessionTime: formattedDuration, answer: nil, isLoading: true)
        if !isRecording { entry.sessionTime = "--:--" }
        qaHistory.append(entry)
        selectedIndex = qaHistory.count - 1
        if isCollapsed { toggleCollapsed() }

        let context = transcriptContext()
        let id = entry.id
        Task {
            let answer = await teachingBrain.getStructuredAnswer(question: question, context: context)
            if let i = qaHistory.firstIndex(where: { $0.id == id }) {
                qaHistory[i].answer = answer
                qaHistory[i].isLoading = false
            }
            reportAIError()
        }
    }

    private func detectLatestQuestion() -> String {
        let recentOthers = dialogueList.filter { $0.speaker == "Others" }.suffix(3)
        let source = recentOthers.isEmpty ? dialogueList.filter { $0.speaker == "Me" }.suffix(1) : recentOthers
        guard !source.isEmpty else { return "What should I say next?" }

        let sentences = source.map(\.text).joined(separator: " ")
            .components(separatedBy: CharacterSet(charactersIn: ".?!"))
        // Prefer the last sentence that was actually a question
        let joined = source.map(\.text).joined(separator: " ")
        if let qRange = joined.range(of: "?", options: .backwards) {
            let before = joined[..<qRange.lowerBound]
            let start = before.lastIndex(where: { ".!?".contains($0) }).map { before.index(after: $0) } ?? before.startIndex
            let q = joined[start...qRange.lowerBound].trimmingCharacters(in: .whitespaces)
            if q.count > 3 { return q }
        }
        return sentences.map { $0.trimmingCharacters(in: .whitespaces) }.last(where: { !$0.isEmpty }) ?? joined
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
        let text = ([a.sayThis] + a.keyPoints).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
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
    public func openSettings() {
        setCompactStyle(false)
        if isCollapsed { toggleCollapsed() }
        showHistory = false
        showSettings = true
    }

    public func close() { onClose?() }
}
