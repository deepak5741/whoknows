import Foundation

// ─────────────────────────────────────────────
// On-Device Whisper Transcription Engine
// Uses Apple Silicon Metal GPU acceleration
// ─────────────────────────────────────────────

public class WhisperTranscriptionEngine {

    private let modelPath: String
    private let whisperBinary: String = "/opt/homebrew/bin/whisper-cli"
    private let queue = DispatchQueue(label: "com.whoknows.whisper", qos: .userInitiated)

    // Callbacks
    public var onSegmentTranscribed: ((_ speaker: String, _ text: String, _ timestamp: Date) -> Void)?

    public init() {
        let baseModel = "/Users/deepakrawat/GhostTeach/Resources/models/ggml-base.en.bin"
        let tinyModel = "/Users/deepakrawat/GhostTeach/Resources/models/ggml-tiny.en.bin"

        if FileManager.default.fileExists(atPath: baseModel) {
            self.modelPath = baseModel
        } else if FileManager.default.fileExists(atPath: tinyModel) {
            self.modelPath = tinyModel
        } else {
            self.modelPath = "/opt/homebrew/Cellar/whisper.cpp/1.9.5/share/whisper.cpp/for-tests-ggml-tiny.bin"
        }
        print("🧠 WhisperEngine loaded model: \(self.modelPath)")
    }

    /// Transcribe a 16kHz mono audio segment for a specific speaker ("Me" or "Others")
    public func transcribeSegment(samples: [Float], speaker: String, timestamp: Date = Date()) {
        guard samples.count >= 8000 else { return } // At least 0.5s of audio

        queue.async { [weak self] in
            guard let self = self else { return }

            let wavData = AudioResampler.create16kWAVData(samples: samples, sampleRate: 16000)
            let tempWAV = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("whisper_\(UUID().uuidString).wav")

            do {
                try wavData.write(to: tempWAV)
                defer { try? FileManager.default.removeItem(at: tempWAV) }

                let process = Process()
                process.executableURL = URL(fileURLWithPath: self.whisperBinary)
                process.arguments = [
                    "-m", self.modelPath,
                    "-f", tempWAV.path,
                    "-nt",
                    "--no-prints",
                    "-l", "en"
                ]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = Pipe()

                try process.run()
                process.waitUntilExit()

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                guard let output = String(data: data, encoding: .utf8) else { return }

                let cleaned = output
                    .replacingOccurrences(of: "\\[_BEG_\\]", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\([a-zA-Z\\s]+\\)", with: "", options: .regularExpression) // remove [whistle], [music]
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                guard !cleaned.isEmpty && cleaned.count > 1 else { return }

                DispatchQueue.main.async {
                    self.onSegmentTranscribed?(speaker, cleaned, timestamp)
                }
            } catch {
                print("⚠️ Whisper transcription error: \(error)")
            }
        }
    }
}
