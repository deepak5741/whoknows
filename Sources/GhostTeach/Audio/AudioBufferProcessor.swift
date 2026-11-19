import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Audio Buffer Processor & RMS Utility
// ─────────────────────────────────────────────

public class AudioBufferProcessor {

    public init() {}

    // ── Calculate RMS volume energy directly from AVAudioPCMBuffer ──
    public static func calculateRMSFromBuffer(buffer: AVAudioPCMBuffer) -> Float {
        guard let floatData = buffer.floatChannelData else { return 0.0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0.0 }
        var sum: Float = 0.0
        let channel = floatData[0]
        for i in 0..<count {
            sum += channel[i] * channel[i]
        }
        let rms = sqrt(sum / Float(count))
        return min(max(rms * 6.0, 0.0), 1.0)
    }
}
