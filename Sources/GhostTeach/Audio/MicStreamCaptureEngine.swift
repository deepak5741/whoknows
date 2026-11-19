import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Stream 1: "Me" (Host Microphone)
// Captures mic audio with Voice Processing (AEC)
// so speaker bleed from meeting is cancelled out.
// ─────────────────────────────────────────────

public class MicStreamCaptureEngine: NSObject {

    private var audioEngine = AVAudioEngine()
    public private(set) var isCapturing = false

    // VAD / segmentation (adaptive noise floor, live partials)
    private let segmenter = SpeechSegmenter(label: "me", minThreshold: 0.012, silenceToFlush: 0.5)

    // Callbacks
    public var onMicLevel: ((Float) -> Void)?
    public var onSegment: ((SpeechSegmenter.Segment) -> Void)?

    public override init() {
        super.init()
        segmenter.onSegment = { [weak self] seg in self?.onSegment?(seg) }
    }

    public func start() throws {
        guard !isCapturing else { return }

        let inputNode = audioEngine.inputNode
        // 🔑 Enable Apple Voice Processing (Hardware Acoustic Echo Cancellation)
        do {
            try inputNode.setVoiceProcessingEnabled(true)
            // Voice processing ducks other apps' audio by default, which made the
            // meeting ("Others") stream too quiet to transcribe. Keep ducking minimal.
            inputNode.voiceProcessingOtherAudioDuckingConfiguration =
                AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
            print("🎙️ Mic Voice Processing (Echo Cancellation) ENABLED, other-audio ducking set to minimum.")
        } catch {
            print("⚠️ Could not enable voice processing: \(error.localizedDescription)")
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        let sampleRate = inputFormat.sampleRate

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self = self, self.isCapturing else { return }

            guard let channelData = buffer.floatChannelData else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            // 1. Calculate RMS
            var sum: Float = 0.0
            let channel = channelData[0]
            for i in 0..<frameCount {
                sum += channel[i] * channel[i]
            }
            let rms = sqrt(sum / Float(frameCount))
            let normalizedLevel = min(max(rms * 5.0, 0.0), 1.0)

            DispatchQueue.main.async {
                self.onMicLevel?(normalizedLevel)
            }

            // 2. Hand mono samples (source rate) to the segmenter
            self.segmenter.feed(Array(UnsafeBufferPointer(start: channel, count: frameCount)))
        }
        segmenter.reset(sourceRate: sampleRate)

        audioEngine.prepare()
        try audioEngine.start()
        isCapturing = true
        print("🎙️ MicStreamCaptureEngine running.")
    }

    public func stop() {
        guard isCapturing else { return }
        isCapturing = false

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        segmenter.flush()
        onMicLevel?(0.0)
        print("🛑 MicStreamCaptureEngine stopped.")
    }
}
