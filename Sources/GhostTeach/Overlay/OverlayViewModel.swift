import SwiftUI
import Foundation
import AppKit

// ─────────────────────────────────────────────
// Dialogue Item — Clean Separated Turn
// ─────────────────────────────────────────────
public struct DialogueItem: Identifiable, Equatable {
    public let id = UUID()
    public var speaker: String // "Me" or "Others"
    public var text: String
    public let timestamp: Date
    public let formattedTime: String

    public init(speaker: String, text: String, timestamp: Date = Date()) {
        self.speaker = speaker
        self.text = text
        self.timestamp = timestamp

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        self.formattedTime = formatter.string(from: timestamp)
    }
}

// ─────────────────────────────────────────────
// Who Knows Master View Model
// Dual-Pipeline Whisper Engine Orchestrator
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
@MainActor
public class OverlayViewModel: ObservableObject {

    // ── Merged Dialogue Timeline ──
    @Published public var dialogueList: [DialogueItem] = []

    // ── Real-Time Audio Meters ──
    @Published public var micLevel: Float = 0.0          // "Me" volume
    @Published public var systemAudioLevel: Float = 0.0  // "Others" volume
    @Published public var isRecording: Bool = false
    @Published public var isMuted: Bool = false          // "Me" mic muted
    @Published public var isOthersMuted: Bool = false    // "Others" audio muted
    @Published public var sessionDuration: TimeInterval = 0

    // ── AI Advice ("What should I say?") ──
    @Published public var aiAdvice: String = ""
    @Published public var isGeneratingAdvice: Bool = false
    @Published public var showAdviceCard: Bool = false
    @Published public var latestQuestion: String = ""
    @Published public var isQuestionCollapsed: Bool = true
    @Published public var userInputText: String = ""
    @Published public var isFocusMode: Bool = false
    public var onFocusWindow: (() -> Void)?

    // ── Settings & Dynamic Transparency Slider ──
    @Published public var showSettingsPopover: Bool = false
    @Published public var transparencyPercent: Double = 93.0 {
        didSet {
            UserDefaults.standard.set(transparencyPercent, forKey: "overlayTransparency")
        }
    }

    // ── Ghost Mode & Window State ──
    @Published public var isCollapsed: Bool = false
    @Published public var isGhostMode: Bool = true
    public var onToggleGhostMode: ((Bool) -> Void)?
    public var onResizeWindow: ((CGFloat, CGFloat) -> Void)?

    // ── Dual Hardware Audio Engines & Whisper Transcriber ──
    public let micEngine = MicStreamCaptureEngine()
    public let systemEngine = SystemStreamCaptureEngine()
    public let whisperEngine = WhisperTranscriptionEngine()
    public let teachingBrain = TeachingBrain()

    private var sessionTimer: Timer?

    public init() {
        if UserDefaults.standard.object(forKey: "overlayTransparency") != nil {
            self.transparencyPercent = UserDefaults.standard.double(forKey: "overlayTransparency")
        }
        setupDualPipelines()
    }

    private func setupDualPipelines() {
        // 1. Mic Stream ("Me") -> Whisper Transcriber
        micEngine.onMicLevel = { [weak self] level in
            Task { @MainActor in
                guard let self = self else { return }
                self.micLevel = self.isMuted ? 0.0 : level
            }
        }

        micEngine.onSpeechSegment = { [weak self] samples, timestamp in
            guard let self = self, !self.isMuted else { return }
            self.whisperEngine.transcribeSegment(samples: samples, speaker: "Me", timestamp: timestamp)
        }

        // 2. System Stream ("Others") -> Whisper Transcriber
        systemEngine.onSystemAudioLevel = { [weak self] level in
            Task { @MainActor in
                guard let self = self else { return }
                self.systemAudioLevel = self.isOthersMuted ? 0.0 : level
            }
        }

        systemEngine.onSpeechSegment = { [weak self] samples, timestamp in
            guard let self = self, !self.isOthersMuted else { return }
            self.whisperEngine.transcribeSegment(samples: samples, speaker: "Others", timestamp: timestamp)
        }

        // 3. Merged Output from Whisper: Updates existing speaker tile instead of stacking extra tiles
        whisperEngine.onSegmentTranscribed = { [weak self] speaker, text, timestamp in
            Task { @MainActor in
                guard let self = self else { return }
                let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else { return }

                // Update the existing tile for this speaker so extra tiles are never accumulated
                if let existingIndex = self.dialogueList.firstIndex(where: { $0.speaker == speaker }) {
                    self.dialogueList[existingIndex].text += " " + cleaned
                } else {
                    let item = DialogueItem(speaker: speaker, text: cleaned, timestamp: timestamp)
                    self.dialogueList.append(item)
                }
            }
        }
    }

    /// Primary Action: "What should I say?"
    public func requestWhatShouldISay() {
        showAdviceCard = true
        isGeneratingAdvice = true
        aiAdvice = ""

        // Extract the latest question/topic from meeting dialogue
        if let othersItem = dialogueList.first(where: { $0.speaker == "Others" }), !othersItem.text.isEmpty {
            let sentences = othersItem.text.components(separatedBy: CharacterSet(charactersIn: ".?!")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            self.latestQuestion = sentences.last ?? othersItem.text
        } else if let meItem = dialogueList.first(where: { $0.speaker == "Me" }), !meItem.text.isEmpty {
            let sentences = meItem.text.components(separatedBy: CharacterSet(charactersIn: ".?!")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            self.latestQuestion = sentences.last ?? meItem.text
        } else {
            self.latestQuestion = "Meeting conversation in progress"
        }

        // Show question while skeleton loading is active
        isQuestionCollapsed = false

        // Send whole transcription to the AI model
        let fullTranscript = dialogueList.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n\n")
        let prompt = """
        Full meeting conversation transcription so far:
        \(fullTranscript.isEmpty ? "The meeting is active." : fullTranscript)

        Current question / context:
        \(latestQuestion)

        Give me 2-3 direct, articulate sentences on exactly what I should say right now in response.
        Be direct, professional, and clear.
        """

        Task {
            let answer = await teachingBrain.getSuggestion(context: prompt, promptType: "general")
            self.aiAdvice = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            self.isGeneratingAdvice = false

            // Once the response arrives from the AI, collapse the question
            withAnimation(.easeInOut(duration: 0.25)) {
                self.isQuestionCollapsed = true
            }
        }
    }

    /// Submit a user typed question/context from the footer text input
    public func submitCustomQuery() {
        let query = userInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            requestWhatShouldISay()
            return
        }

        showAdviceCard = true
        isGeneratingAdvice = true
        latestQuestion = query
        userInputText = ""
        isQuestionCollapsed = false
        aiAdvice = ""

        let fullTranscript = dialogueList.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n\n")
        let prompt = """
        Full meeting conversation transcription so far:
        \(fullTranscript.isEmpty ? "The meeting is active." : fullTranscript)

        User prompt / specific question:
        \(query)

        Give a direct, articulate answer or guidance in response to the user's prompt in the context of this meeting.
        """

        Task {
            let answer = await teachingBrain.getSuggestion(context: prompt, promptType: "general")
            self.aiAdvice = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            self.isGeneratingAdvice = false
            withAnimation(.easeInOut(duration: 0.25)) {
                self.isQuestionCollapsed = true
            }
        }
    }

    /// Dismiss advice card
    public func dismissAdvice() {
        withAnimation {
            showAdviceCard = false
        }
    }

    /// Toggle Mic Mute (Me)
    public func toggleMute() {
        isMuted.toggle()
        if isMuted {
            micLevel = 0.0
        }
    }

    /// Toggle Audio Capture Mute (Other Person / Meeting)
    public func toggleOthersMute() {
        isOthersMuted.toggle()
        if isOthersMuted {
            systemAudioLevel = 0.0
        }
    }

    /// Start listening session (Starts both isolated streams)
    public func startSession() {
        guard !isRecording else { return }
        isRecording = true
        isMuted = false
        sessionDuration = 0
        dialogueList.removeAll()

        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sessionDuration += 1
            }
        }

        // 1. Start Mic Stream ("Me") with Voice Processing (AEC)
        do {
            try micEngine.start()
        } catch {
            print("⚠️ MicStream start failed: \(error)")
        }

        // 2. Start System Stream ("Others") via Core Audio Process Tap
        do {
            try systemEngine.start()
        } catch {
            print("⚠️ SystemStream start failed: \(error)")
        }
    }

    /// Stop listening session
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

    /// Toggle Recording
    public func toggleRecording() {
        if isRecording {
            stopSession()
        } else {
            startSession()
        }
    }

    /// Save Transcripts Locally (Markdown)
    public func exportTranscript() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let fileName = "Who_Knows_Transcript_\(Int(Date().timeIntervalSince1970)).md"
        let fileURL = home.appendingPathComponent("Desktop/\(fileName)")

        var md = "# Meeting Transcript — Who Knows\n\n"
        md += "**Date:** \(Date().formatted())\n"
        md += "**Duration:** \(formattedDuration)\n\n"
        md += "## Timeline\n\n"

        for item in dialogueList {
            let tag = (item.speaker == "Me") ? "👤 **Me**" : "🎓 **Others**"
            md += "- `\(item.formattedTime)` \(tag): \(item.text)\n\n"
        }

        try? md.write(to: fileURL, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    /// Toggle Collapsed Floating Pill
    public func toggleCollapsed() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            isCollapsed.toggle()
        }
        if isCollapsed {
            onResizeWindow?(380, 48)
        } else {
            onResizeWindow?(700, 350)
        }
    }

    /// Toggle Ghost Mode
    public func toggleGhostMode() {
        isGhostMode.toggle()
        onToggleGhostMode?(isGhostMode)
    }

    /// Toggle Focus Mode (Tab + F: 0% transparency, brings window to key focus)
    public func toggleFocusMode() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isFocusMode.toggle()
        }
        if isFocusMode {
            onFocusWindow?()
        }
    }

    /// Format session duration as MM:SS
    public var formattedDuration: String {
        let minutes = (Int(sessionDuration) % 3600) / 60
        let seconds = Int(sessionDuration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
