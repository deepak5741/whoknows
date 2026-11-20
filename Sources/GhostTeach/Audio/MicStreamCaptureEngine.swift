import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Stream 1: "Me" (Host Microphone)
// Captures mic audio with Voice Processing (AEC)
// so speaker bleed from meeting is cancelled out.
//
// Restarts itself when the audio hardware changes. When a call starts,
// Bluetooth buds switch from A2DP to headset (HFP) mode, the input
// format changes and AVAudioEngine stops — without this the "Me"
// stream silently died as soon as the meeting began.
// ─────────────────────────────────────────────

public class MicStreamCaptureEngine: NSObject {

    private var audioEngine = AVAudioEngine()
    public private(set) var isCapturing = false

    // VAD / segmentation (adaptive noise floor, live partials)
    private let segmenter = SpeechSegmenter(label: "me", minThreshold: 0.006, silenceToFlush: 0.5)

    private var configObserver: NSObjectProtocol?
    private var restartWork: DispatchWorkItem?
    private var lastLevelSent = Date.distantPast

    // Callbacks
    public var onMicLevel: ((Float) -> Void)?
    public var onSegment: ((SpeechSegmenter.Segment) -> Void)?
    public var onError: ((String) -> Void)?

    public override init() {
        super.init()
        segmenter.onSegment = { [weak self] seg in self?.onSegment?(seg) }
    }

    public func start() throws {
        guard !isCapturing else { return }

        let inputNode = audioEngine.inputNode
        // Apple Voice Processing (echo cancellation)
        do {
            try inputNode.setVoiceProcessingEnabled(true)
            // Voice processing ducks other apps' audio by default, which made the
            // meeting ("Others") stream too quiet to transcribe. Keep ducking minimal.
            inputNode.voiceProcessingOtherAudioDuckingConfiguration =
                AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
            inputNode.isVoiceProcessingAGCEnabled = true   // lift soft speech
        } catch {
            print("⚠️ Could not enable voice processing: \(error.localizedDescription)")
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        let sampleRate = inputFormat.sampleRate
        guard sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "MicStream", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone input available"])
        }
        print("🎙️ Mic format: \(sampleRate) Hz, \(inputFormat.channelCount) ch")
        segmenter.reset(sourceRate: sampleRate)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self, self.isCapturing,
                  let channelData = buffer.floatChannelData else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            let channel = channelData[0]
            var sum: Float = 0
            for i in 0..<frameCount { sum += channel[i] * channel[i] }
            let rms = sqrt(sum / Float(frameCount))

            // Meter at ~20 Hz instead of every buffer (was flooding the main thread)
            let now = Date()
            if now.timeIntervalSince(self.lastLevelSent) >= 0.05 {
                self.lastLevelSent = now
                let level = min(max(rms * 5.0, 0.0), 1.0)
                DispatchQueue.main.async { self.onMicLevel?(level) }
            }

            self.segmenter.feed(Array(UnsafeBufferPointer(start: channel, count: frameCount)))
        }

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: audioEngine, queue: .main
        ) { [weak self] _ in self?.scheduleRestart() }

        audioEngine.prepare()
        try audioEngine.start()
        isCapturing = true
        print("🎙️ MicStreamCaptureEngine running.")
    }

    public func stop() {
        guard isCapturing else { return }
        isCapturing = false
        restartWork?.cancel()
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
        configObserver = nil
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        segmenter.flush()
        onMicLevel?(0.0)
        print("🛑 MicStreamCaptureEngine stopped.")
    }

    /// Hardware changed (device switch, Bluetooth HFP/A2DP, sample rate). Rebuild the engine.
    private func scheduleRestart() {
        guard isCapturing else { return }
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isCapturing else { return }
            print("🔁 Mic configuration changed — restarting mic capture.")
            self.stop()
            self.audioEngine = AVAudioEngine()   // voice processing needs a fresh engine
            do {
                try self.start()
            } catch {
                print("⚠️ Mic restart failed: \(error.localizedDescription)")
                self.onError?("Microphone stopped: \(error.localizedDescription)")
            }
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
}
