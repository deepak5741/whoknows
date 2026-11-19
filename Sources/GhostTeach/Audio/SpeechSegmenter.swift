import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Speech Segmenter (shared by "Me" and "Others")
//
// • Adaptive energy VAD: tracks the background noise floor so
//   meeting comfort-noise / hiss is not mistaken for speech.
// • Ends an utterance after a short pause (default 0.5 s).
// • Emits partial snapshots while someone is still talking so the
//   transcript updates live instead of waiting for the pause.
// • Keeps audio at the source rate and resamples each snapshot in
//   one go with AVAudioConverter (anti-aliased, no chunk seams).
// ─────────────────────────────────────────────

public final class SpeechSegmenter {

    public struct Segment {
        public let utteranceID: UUID
        public let samples16k: [Float]
        public let isFinal: Bool
        public let startedAt: Date
    }

    public var onSegment: ((Segment) -> Void)?

    // Tunables
    private let minThreshold: Float
    private let noiseMultiplier: Float = 2.8
    private let silenceToFlush: Double
    private let partialEvery: Double = 1.2
    private let maxUtterance: Double = 9
    private let minSpeech: Double = 0.35
    private let preRoll: Double = 0.25

    private let queue: DispatchQueue
    private var sourceRate: Double = 48000

    // State (queue-confined)
    private var noiseFloor: Float = 0.003
    private var speaking = false
    private var buffer: [Float] = []
    private var preBuffer: [Float] = []
    private var speechSeconds: Double = 0
    private var silenceSeconds: Double = 0
    private var sinceLastPartial: Double = 0
    private var utteranceID = UUID()
    private var startedAt = Date()

    public init(label: String, minThreshold: Float, silenceToFlush: Double = 0.5) {
        self.queue = DispatchQueue(label: "com.whoknows.segmenter.\(label)", qos: .userInitiated)
        self.minThreshold = minThreshold
        self.silenceToFlush = silenceToFlush
    }

    /// Call when the capture format changes. Drops any half-finished utterance.
    public func reset(sourceRate: Double) {
        queue.async {
            self.sourceRate = sourceRate
            self.endUtterance(emit: false)
            self.preBuffer.removeAll()
        }
    }

    /// Flush what we have (e.g. on stop).
    public func flush() {
        queue.async { if self.speaking { self.endUtterance(emit: true) } }
    }

    /// Feed mono float samples at the source rate. Safe to call from audio threads.
    public func feed(_ mono: [Float]) {
        guard !mono.isEmpty else { return }
        queue.async { self.process(mono) }
    }

    // MARK: - Internals

    private func process(_ chunk: [Float]) {
        let seconds = Double(chunk.count) / sourceRate
        var sum: Float = 0
        for s in chunk { sum += s * s }
        let rms = sqrt(sum / Float(chunk.count))
        let threshold = max(minThreshold, noiseFloor * noiseMultiplier)
        let isSpeech = rms > threshold

        if !speaking {
            // Learn the noise floor only while nobody is talking
            if !isSpeech {
                noiseFloor = noiseFloor * 0.97 + rms * 0.03
            }
            preBuffer.append(contentsOf: chunk)
            let maxPre = Int(preRoll * sourceRate)
            if preBuffer.count > maxPre { preBuffer.removeFirst(preBuffer.count - maxPre) }

            if isSpeech {
                speaking = true
                utteranceID = UUID()
                startedAt = Date()
                buffer = preBuffer
                preBuffer.removeAll()
                speechSeconds = seconds
                silenceSeconds = 0
                sinceLastPartial = 0
            }
            return
        }

        buffer.append(contentsOf: chunk)
        sinceLastPartial += seconds
        if isSpeech {
            speechSeconds += seconds
            silenceSeconds = 0
        } else {
            silenceSeconds += seconds
        }

        let total = Double(buffer.count) / sourceRate
        if silenceSeconds >= silenceToFlush || total >= maxUtterance {
            endUtterance(emit: true)
        } else if sinceLastPartial >= partialEvery, speechSeconds >= minSpeech {
            sinceLastPartial = 0
            emit(final: false)
        }
    }

    private func endUtterance(emit shouldEmit: Bool) {
        if shouldEmit, speaking, speechSeconds >= minSpeech {
            // Trim most of the trailing silence; keep ~0.2 s so words aren't clipped
            let trailing = max(0, silenceSeconds - 0.2)
            let trim = min(buffer.count, Int(trailing * sourceRate))
            if trim > 0 { buffer.removeLast(trim) }
            emit(final: true)
        }
        speaking = false
        buffer.removeAll(keepingCapacity: true)
        speechSeconds = 0
        silenceSeconds = 0
        sinceLastPartial = 0
    }

    private func emit(final: Bool) {
        let samples = Self.resample(buffer, from: sourceRate)
        guard samples.count >= 4000 else { return }
        onSegment?(Segment(utteranceID: utteranceID, samples16k: samples, isFinal: final, startedAt: startedAt))
    }

    /// High-quality resample of a whole snapshot to 16 kHz mono.
    static func resample(_ input: [Float], from rate: Double) -> [Float] {
        guard !input.isEmpty else { return [] }
        if rate == 16000 { return input }
        guard let inFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let outFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inFmt, to: outFmt),
              let inBuf = AVAudioPCMBuffer(pcmFormat: inFmt, frameCapacity: AVAudioFrameCount(input.count)) else {
            return AudioResampler.resampleTo16k(input: input, inputSampleRate: rate)
        }
        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        inBuf.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { src in
            inBuf.floatChannelData![0].update(from: src.baseAddress!, count: input.count)
        }
        let outCap = AVAudioFrameCount(Double(input.count) * 16000 / rate + 1024)
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: outCap) else { return [] }

        var fed = false
        var err: NSError?
        let status = converter.convert(to: outBuf, error: &err) { _, outStatus in
            if fed { outStatus.pointee = .endOfStream; return nil }
            fed = true
            outStatus.pointee = .haveData
            return inBuf
        }
        guard status != .error, let data = outBuf.floatChannelData else {
            return AudioResampler.resampleTo16k(input: input, inputSampleRate: rate)
        }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(outBuf.frameLength)))
    }
}
