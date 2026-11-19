import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Pure Audio Capture Engine (Microphone Focused)
// ─────────────────────────────────────────────
// Captures raw microphone audio and routes directly
// into speech transcription with zero audio loss.
// ─────────────────────────────────────────────

public class AudioCaptureEngine: NSObject {

    private var micEngine = AVAudioEngine()
    public private(set) var isCapturing = false

    // ── Callbacks ──
    /// Passes raw native audio buffer directly to speech transcriber
    public var onRawPCMBuffer: ((AVAudioPCMBuffer) -> Void)?

    /// Real-time audio levels (0.0 to 1.0) for UI activity meters
    public var onMicLevelChanged: ((Float) -> Void)?

    public override init() {
        super.init()
    }

    // ── Start Capturing ──
    public func startCapture() async throws {
        guard !isCapturing else { return }

        // 1. Request Microphone permission
        let micGranted = await requestMicPermission()
        guard micGranted else {
            print("⚠️ Microphone permission denied.")
            throw NSError(domain: "GhostTeachAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Microphone permission denied."])
        }

        isCapturing = true

        // 2. Start Microphone capture
        try startMicCapture()

        print("🎤 Microphone capture started successfully.")
    }

    // ── Stop Capturing ──
    public func stopCapture() async {
        guard isCapturing else { return }

        micEngine.stop()
        micEngine.inputNode.removeTap(onBus: 0)

        isCapturing = false
        onMicLevelChanged?(0.0)
        print("🛑 Microphone capture stopped.")
    }

    // ── Mic Permission Request ──
    private func requestMicPermission() async -> Bool {
        if #available(macOS 14.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    // ── Microphone Capture (AVAudioEngine) ──
    private func startMicCapture() throws {
        let inputNode = micEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        let bufferSize: AVAudioFrameCount = 1024

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: inputFormat) { [weak self] buffer, _ in
            guard let self = self, self.isCapturing else { return }

            // 1. Feed raw native buffer straight to speech recognizer
            self.onRawPCMBuffer?(buffer)

            // 2. Volume energy for visual meter
            let level = AudioBufferProcessor.calculateRMSFromBuffer(buffer: buffer)
            DispatchQueue.main.async {
                self.onMicLevelChanged?(level)
            }
        }

        micEngine.prepare()
        try micEngine.start()
        print("🎙️ Mic tap active (format: \(inputFormat.sampleRate)Hz, \(inputFormat.channelCount)ch).")
    }
}
