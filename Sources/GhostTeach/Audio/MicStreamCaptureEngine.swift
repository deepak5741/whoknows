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

    // VAD & Segment Accumulation
    private var accumulatedSamples = [Float]()
    private var silenceFramesCount = 0
    private let silenceFramesThreshold = 18 // ~0.75s at 40ms buffers
    private let speechEnergyThreshold: Float = 0.035

    // Callbacks
    public var onMicLevel: ((Float) -> Void)?
    public var onSpeechSegment: ((_ samples: [Float], _ timestamp: Date) -> Void)?

    public override init() {
        super.init()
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

            // 2. Extract mono samples
            var rawSamples = [Float](repeating: 0, count: frameCount)
            for i in 0..<frameCount {
                rawSamples[i] = channel[i]
            }

            // 3. Resample to 16kHz
            let resampled = AudioResampler.resampleTo16k(input: rawSamples, inputSampleRate: sampleRate)

            // 4. Voice Activity Detection & Segmentation
            if rms > self.speechEnergyThreshold {
                self.silenceFramesCount = 0
                self.accumulatedSamples.append(contentsOf: resampled)
            } else {
                if !self.accumulatedSamples.isEmpty {
                    self.silenceFramesCount += 1
                    self.accumulatedSamples.append(contentsOf: resampled) // include trailing pad

                    if self.silenceFramesCount >= self.silenceFramesThreshold {
                        // Utterance complete! Flush to Whisper
                        let segment = self.accumulatedSamples
                        self.accumulatedSamples.removeAll()
                        self.silenceFramesCount = 0

                        if segment.count >= 12000 { // at least 0.75s of speech
                            let timestamp = Date()
                            self.onSpeechSegment?(segment, timestamp)
                        }
                    }
                }
            }

            // 5. Force a flush during long monologues (~12 s) so text keeps flowing
            if self.accumulatedSamples.count >= 16000 * 12 {
                let segment = self.accumulatedSamples
                self.accumulatedSamples.removeAll()
                self.silenceFramesCount = 0
                self.onSpeechSegment?(segment, Date())
            }
        }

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
        accumulatedSamples.removeAll()
        onMicLevel?(0.0)
        print("🛑 MicStreamCaptureEngine stopped.")
    }
}
