import Foundation
import Speech
import AVFoundation

// ─────────────────────────────────────────────
// Real-Time Speech Transcription Engine
// Continuous streaming with automatic rollover & recovery
// ─────────────────────────────────────────────

public class TranscriptionEngine {

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    public private(set) var isRunning = false
    private var isRestarting = false
    private let restartLock = NSLock()

    // Automatic rollover timer (Apple Speech Server has ~60s limit per task)
    private var rolloverTimer: Timer?
    private var lastResultTime: Date = Date()

    // ── Callbacks ──
    /// Passes real-time text snippet from the active utterance
    public var onLiveSnippet: ((_ snippet: String) -> Void)?
    /// Passes finalized completed sentence/turn
    public var onFinalizedPhrase: ((_ phrase: String) -> Void)?
    public var onError: ((_ message: String) -> Void)?

    public init() {}

    // ── Request Permission ──
    public static func requestPermission() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .authorized {
            return true
        }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    // ── Start Live Streaming Transcription ──
    public func start() throws {
        guard !isRunning else { return }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            throw NSError(domain: "GhostTeachTranscription", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer is not available for en-US."])
        }

        self.isRunning = true
        startNewTask()
        print("🎙️ Real-time continuous speech transcription started.")
    }

    // ── Start a fresh recognition task ──
    private func startNewTask() {
        restartLock.lock()
        defer { restartLock.unlock() }

        guard isRunning else { return }

        // Clean up any old task safely
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        rolloverTimer?.invalidate()
        rolloverTimer = nil

        guard let recognizer = speechRecognizer, recognizer.isAvailable else { return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = false
        if #available(macOS 13.0, *) {
            req.addsPunctuation = true
        }

        self.recognitionRequest = req
        self.lastResultTime = Date()

        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self, self.isRunning else { return }

            if let result = result {
                self.lastResultTime = Date()
                let formatted = result.bestTranscription.formattedString
                let isFinal = result.isFinal

                DispatchQueue.main.async {
                    if isFinal {
                        self.onFinalizedPhrase?(formatted)
                    } else {
                        self.onLiveSnippet?(formatted)
                    }
                }

                if isFinal {
                    // Task completed naturally; start a fresh one seamlessly
                    self.seamlessRestart()
                    return
                }
            }

            if let error = error {
                let nsError = error as NSError
                // Codes 216 / 1110 / 209 are standard stream disconnects or timeouts
                print("ℹ️ Speech task ended (\(nsError.code): \(nsError.localizedDescription)). Auto-recovering...")
                self.seamlessRestart()
            }
        }

        // Schedule rollover before Apple's ~60s server cutoff (roll over smoothly at 45s)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isRunning else { return }
            self.rolloverTimer = Timer.scheduledTimer(withTimeInterval: 45.0, repeats: false) { [weak self] _ in
                self?.seamlessRestart()
            }
        }
    }

    // ── Seamless Restart / Rollover ──
    private func seamlessRestart() {
        guard isRunning else { return }
        guard !isRestarting else { return }
        isRestarting = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self, self.isRunning else {
                self?.isRestarting = false
                return
            }
            // Briefly yield and start a new request
            Thread.sleep(forTimeInterval: 0.1)
            self.startNewTask()
            self.isRestarting = false
        }
    }

    // ── Ingest Audio Buffer from Mic ──
    public func appendAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard isRunning, !isRestarting, let req = recognitionRequest else { return }
        req.append(buffer)
    }

    // ── Stop Transcription ──
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        rolloverTimer?.invalidate()
        rolloverTimer = nil

        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil

        print("🛑 Real-time speech transcription stopped.")
    }
}
