import Foundation
import AppKit

// ─────────────────────────────────────────────
// On-Device Whisper Transcription Engine
//
// Keeps one `whisper-server` process running with the model already
// loaded on the GPU, so each utterance takes ~0.2 s instead of the
// ~1 s+ it took to spawn `whisper-cli` and reload the model every time.
// Falls back to `whisper-cli` if the server can't start.
//
// Supports live partials: while someone is still talking we send
// snapshots of their utterance; the final result replaces them.
// ─────────────────────────────────────────────

public class WhisperTranscriptionEngine {

    public struct Result {
        public let speaker: String
        public let utteranceID: UUID
        public let text: String
        public let isFinal: Bool
        public let timestamp: Date
    }

    public var onResult: ((Result) -> Void)?

    private let modelPath: String
    private let serverBinary: String?
    private let cliBinary: String?
    private let port = 8178
    private var serverProcess: Process?
    private let readyLock = NSLock()
    private var _serverReady = false
    private var serverReady: Bool {
        get { readyLock.withLock { _serverReady } }
        set { readyLock.withLock { _serverReady = newValue } }
    }
    private var starting = false
    private var terminating = false

    private let stateQueue = DispatchQueue(label: "com.whoknows.whisper.state")
    private let finalQueue = OperationQueue()
    private var partialInFlight: Set<String> = []
    private var finalized: Set<UUID> = []

    public init() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let roots = [
            Bundle.main.resourcePath.map { "\($0)/models" },
            "\(home)/GhostTeach/Resources/models",
            "\(home)/Library/Application Support/WhoKnows/models"
        ].compactMap { $0 }
        let names = ["ggml-base.en.bin", "ggml-tiny.en.bin"]
        modelPath = names.lazy.flatMap { n in roots.map { "\($0)/\(n)" } }.first { fm.fileExists(atPath: $0) }
            ?? "\(home)/GhostTeach/Resources/models/ggml-base.en.bin"

        let bins = ["/opt/homebrew/bin", "/usr/local/bin"]
        serverBinary = bins.map { "\($0)/whisper-server" }.first { fm.isExecutableFile(atPath: $0) }
        cliBinary = bins.map { "\($0)/whisper-cli" }.first { fm.isExecutableFile(atPath: $0) }

        finalQueue.maxConcurrentOperationCount = 1
        finalQueue.qualityOfService = .userInitiated

        print("🧠 Whisper model: \(modelPath)")
        startServer()

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
            self?.terminating = true
            self?.serverProcess?.terminate()
        }
    }

    deinit { serverProcess?.terminate() }

    // MARK: - Server lifecycle

    private func startServer() {
        let already: Bool = readyLock.withLock { if starting { return true }; starting = true; return false }
        guard !already else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            defer { readyLock.withLock { starting = false } }
            if ping() { serverReady = true; print("🧠 Reusing whisper-server on :\(port)"); return }
            guard let bin = serverBinary else { print("⚠️ whisper-server not found, using whisper-cli"); return }

            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["-m", modelPath, "--host", "127.0.0.1", "--port", "\(port)",
                           "-t", "4", "-nt", "-sns", "-l", "en"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            // If the server crashes, fall back to the CLI and bring it back up
            p.terminationHandler = { [weak self] _ in
                guard let self, !self.terminating else { return }
                print("⚠️ whisper-server exited — restarting")
                self.serverReady = false
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) { self.startServer() }
            }
            do { try p.run() } catch { print("⚠️ whisper-server failed: \(error)"); return }
            serverProcess = p

            for _ in 0..<60 {               // up to ~15 s for model load
                if ping() { serverReady = true; print("🧠 whisper-server ready on :\(port)"); return }
                Thread.sleep(forTimeInterval: 0.25)
            }
            print("⚠️ whisper-server did not come up, using whisper-cli")
        }
    }

    private func ping() -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 0.5
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            // Must be *our* whisper server, not some other app on the same port
            ok = (resp as? HTTPURLResponse)?.statusCode == 200 &&
                 (data.flatMap { String(data: $0, encoding: .utf8) }?.contains("Whisper") ?? false)
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 1)
        return ok
    }

    // MARK: - Public API

    /// Transcribe a 16 kHz mono snapshot. Partials are dropped if one is already running
    /// for that speaker (latest audio wins); finals are always processed, in order.
    public func transcribe(samples: [Float], speaker: String, utteranceID: UUID, isFinal: Bool, timestamp: Date,
                           prompt: String? = nil) {
        guard samples.count >= 4000 else { return }
        let duration = Double(samples.count) / 16000

        if isFinal {
            stateQueue.sync {
                if finalized.count > 2000 { finalized.removeAll() }
                _ = finalized.insert(utteranceID)
            }
            finalQueue.addOperation { [weak self] in
                guard let self else { return }
                let text = self.run(samples, duration: duration, prompt: prompt)
                self.deliver(Result(speaker: speaker, utteranceID: utteranceID, text: text ?? "", isFinal: true, timestamp: timestamp))
            }
        } else {
            guard serverReady else { return } // partials only when fast path is up
            let busy: Bool = stateQueue.sync {
                if partialInFlight.contains(speaker) { return true }
                partialInFlight.insert(speaker); return false
            }
            guard !busy else { return }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                let text = self.run(samples, duration: duration, prompt: prompt)
                let stale: Bool = self.stateQueue.sync {
                    self.partialInFlight.remove(speaker)
                    return self.finalized.contains(utteranceID)
                }
                guard !stale, let text, !text.isEmpty else { return }
                self.deliver(Result(speaker: speaker, utteranceID: utteranceID, text: text, isFinal: false, timestamp: timestamp))
            }
        }
    }

    private func deliver(_ r: Result) {
        DispatchQueue.main.async { self.onResult?(r) }
    }

    // MARK: - Inference

    private func run(_ samples: [Float], duration: Double, prompt: String?) -> String? {
        let wav = AudioResampler.create16kWAVData(samples: samples, sampleRate: 16000)
        var raw: String? = nil
        if serverReady {
            raw = viaServer(wav, prompt: prompt)
            if raw == nil { serverReady = false; startServer() }   // re-check / restart in background
        }
        if raw == nil { raw = viaCLI(wav, prompt: prompt) }
        return raw.map { Self.clean($0, duration: duration) }
    }

    private func viaServer(_ wav: Data, prompt: String?) -> String? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/inference") else { return nil }
        let boundary = "wk-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("response_format", "json")
        field("temperature", "0")
        if let prompt, !prompt.isEmpty { field("prompt", prompt) }   // previous words → better continuity
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wav)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let sem = DispatchSemaphore(value: 0)
        var text: String?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            defer { sem.signal() }
            guard let data, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            text = obj["text"] as? String
        }.resume()
        _ = sem.wait(timeout: .now() + 11)
        if text == nil { print("⚠️ whisper-server request failed, falling back to CLI") }
        return text
    }

    private func viaCLI(_ wav: Data, prompt: String?) -> String? {
        guard let cli = cliBinary else { return nil }
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("wk_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try wav.write(to: tmp)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: cli)
            p.arguments = ["-m", modelPath, "-f", tmp.path, "-nt", "--no-prints", "-sns", "-l", "en"]
                + ((prompt?.isEmpty == false) ? ["--prompt", prompt!] : [])
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(data: data, encoding: .utf8)
        } catch {
            print("⚠️ whisper-cli error: \(error)")
            return nil
        }
    }

    // MARK: - Cleanup of Whisper's non-speech output

    /// Phrases Whisper hallucinates on noise/silence. Dropped only when they are the whole
    /// result of a short clip — a real "Okay." or "Thank you." in a longer turn is kept.
    private static let hallucinations: Set<String> = [
        "you", "thank you", "thanks", "thank you very much", "thanks for watching",
        "thank you for watching", "bye", "okay", "so", "uh", "um", "hmm", "i", "the end"
    ]

    static func clean(_ raw: String, duration: Double = 0) -> String {
        var s = raw
        for pattern in ["\\[[^\\]]*\\]", "\\([^)]*\\)", "\\*[^*]*\\*", "♪+"] {
            s = s.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bare = s.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        if bare.isEmpty { return "" }
        if hallucinations.contains(bare) && duration < 1.6 { return "" }
        guard s.rangeOfCharacter(from: .letters) != nil else { return "" }
        return s
    }
}
