import Foundation
import AVFoundation

// ─────────────────────────────────────────────
// Audio Resampler & 16kHz WAV Utility
// ─────────────────────────────────────────────

public class AudioResampler {

    /// Create standard 16-bit PCM WAV file in memory
    public static func create16kWAVData(samples: [Float], sampleRate: Int = 16000) -> Data {
        var data = Data()
        let numSamples = Int32(samples.count)
        let byteRate = Int32(sampleRate * 2)
        let blockAlign = Int16(2)
        let bitsPerSample = Int16(16)
        let dataSize = Int32(numSamples * 2)
        let chunkSize = 36 + dataSize

        // RIFF header
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        data.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"

        // "fmt " chunk
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        data.append(contentsOf: withUnsafeBytes(of: Int32(16).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: Int16(1).littleEndian) { Array($0) }) // PCM
        data.append(contentsOf: withUnsafeBytes(of: Int16(1).littleEndian) { Array($0) }) // Mono
        data.append(contentsOf: withUnsafeBytes(of: Int32(sampleRate).littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
        data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })

        // "data" chunk
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })

        // Convert Float32 (-1.0...1.0) to 16-bit Signed Integer
        data.reserveCapacity(data.count + Int(dataSize))
        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let intSample = Int16(clamped * 32767.0)
            data.append(contentsOf: withUnsafeBytes(of: intSample.littleEndian) { Array($0) })
        }

        return data
    }

    /// Resample arbitrary sample rate Float32 buffer to 16000 Hz Mono
    public static func resampleTo16k(input: [Float], inputSampleRate: Double) -> [Float] {
        guard inputSampleRate != 16000.0 else { return input }
        guard inputSampleRate > 0 && !input.isEmpty else { return [] }

        let ratio = inputSampleRate / 16000.0
        let outputCount = Int(Double(input.count) / ratio)
        var output = [Float]()
        output.reserveCapacity(outputCount)

        for i in 0..<outputCount {
            let srcIndex = Double(i) * ratio
            let indexLow = Int(srcIndex)
            let indexHigh = min(indexLow + 1, input.count - 1)
            let frac = Float(srcIndex - Double(indexLow))

            let sample = (1.0 - frac) * input[indexLow] + frac * input[indexHigh]
            output.append(sample)
        }

        return output
    }
}
