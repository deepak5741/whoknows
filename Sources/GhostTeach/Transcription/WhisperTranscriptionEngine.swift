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

    /// One persistent `whisper-server` with a model loaded on the GPU
    final class Server {
        let modelPath: String
        let port: Int
        private let binary: String?
        private let extraArgs: [String]
        private var process: Process?
        private let lock = NSLock()
        private var _ready = false
        private var starting = false
        var terminating = false
        var ready: Bool {
            get { lock.withLock { _ready } }
            set { lock.withLock { _ready = newValue } }
        }

        init(modelPath: String, port: Int, binary: String?, extraArgs: [String]) {
            self.modelPath = modelPath; self.port = port; self.binary = binary; self.extraArgs = extraArgs
        }

        func start() {
            let already: Bool = lock.withLock { if starting { return true }; starting = true; return false }
            guard !already else { return }
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                defer { lock.withLock { starting = false } }
                // A server left over from an older run may have another model loaded — replace it
                if ping() {
                    let k = Process()
                    k.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
                    k.arguments = ["-f", "whisper-server.*--port \(port)"]
                    try? k.run(); k.waitUntilExit()
                    Thread.sleep(forTimeInterval: 0.5)
                }
                guard let binary else { print("⚠️ whisper-server not found, using whisper-cli"); return }
                let p = Process()
                p.executableURL = URL(fileURLWithPath: binary)
                p.arguments = ["-m", modelPath, "--host", "127.0.0.1", "--port", "\(port)",
                               "-t", "4", "-nt", "-sns", "-l", "en"] + extraArgs
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                p.terminationHandler = { [weak self] _ in
                    guard let self, !self.terminating else { return }
                    print("⚠️ whisper-server :\(self.port) exited — restarting")
                    self.ready = false
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1) { self.start() }
                }
                do { try p.run() } catch { print("⚠️ whisper-server failed: \(error)"); return }
                process = p
                for _ in 0..<120 {               // up to ~30 s for a large model load
                    if ping() { ready = true; print("🧠 whisper-server ready on :\(port) (\((modelPath as NSString).lastPathComponent))"); return }
                    Thread.sleep(forTimeInterval: 0.25)
                }
                print("⚠️ whisper-server :\(port) did not come up")
            }
        }

        func stop() { terminating = true; process?.terminate() }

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

        func infer(_ wav: Data, prompt: String?, timeout: Double) -> String? {
            guard let url = URL(string: "http://127.0.0.1:\(port)/inference") else { return nil }
            let boundary = "wk-\(UUID().uuidString)"
            var body = Data()
            func field(_ name: String, _ value: String) {
                body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
            }
            field("response_format", "json")
            field("temperature", "0")
            if let prompt, !prompt.isEmpty { field("prompt", prompt) }   // glossary + previous words
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
            body.append(wav)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = timeout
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
            _ = sem.wait(timeout: .now() + timeout + 1)
            return text
        }
    }

    /// Fast model (base.en): live words while someone is still talking.
    private let fast: Server
    /// Accurate model (large-v3-turbo): re-transcribes each finished utterance, so the
    /// final text gets tech terms and soft speech right. nil if the model isn't installed.
    private let accurate: Server?
    private let cliBinary: String?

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
        func find(_ names: [String]) -> String? {
            names.lazy.flatMap { n in roots.map { "\($0)/\(n)" } }.first { fm.isReadableFile(atPath: $0) }
        }
        let fastModel = find(["ggml-base.en.bin", "ggml-small.en.bin", "ggml-tiny.en.bin"])
            ?? "\(home)/GhostTeach/Resources/models/ggml-base.en.bin"
        let accurateModel = find(["ggml-large-v3-turbo-q5_0.bin", "ggml-large-v3-turbo.bin", "ggml-small.en.bin"])

        let bins = ["/opt/homebrew/bin", "/usr/local/bin"]
        let serverBinary = bins.map { "\($0)/whisper-server" }.first { fm.isExecutableFile(atPath: $0) }
        cliBinary = bins.map { "\($0)/whisper-cli" }.first { fm.isExecutableFile(atPath: $0) }

        fast = Server(modelPath: fastModel, port: 8178, binary: serverBinary, extraArgs: [])
        // -ac 768: encode ~15 s of audio instead of 30 s (utterances are ≤ 9 s) — ~2x faster
        accurate = accurateModel.map { Server(modelPath: $0, port: 8179, binary: serverBinary, extraArgs: ["-ac", "768"]) }

        finalQueue.maxConcurrentOperationCount = 1
        finalQueue.qualityOfService = .userInitiated

        print("🧠 Whisper live model: \(fastModel)")
        print("🧠 Whisper final model: \(accurateModel ?? "none — using live model")")
        fast.start()
        accurate?.start()

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
            self?.fast.stop()
            self?.accurate?.stop()
        }
    }

    deinit { fast.stop(); accurate?.stop() }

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
                // If finals pile up (long back-and-forth), use the fast model to keep up
                let useAccurate = self.finalQueue.operationCount <= 2
                let text = self.run(samples, duration: duration, prompt: prompt, accurate: useAccurate)
                self.deliver(Result(speaker: speaker, utteranceID: utteranceID, text: text ?? "", isFinal: true, timestamp: timestamp))
            }
        } else {
            guard fast.ready else { return } // partials only when the fast server is up
            let busy: Bool = stateQueue.sync {
                if partialInFlight.contains(speaker) { return true }
                partialInFlight.insert(speaker); return false
            }
            guard !busy else { return }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                let text = self.run(samples, duration: duration, prompt: prompt, accurate: false)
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

    private func run(_ samples: [Float], duration: Double, prompt: String?, accurate useAccurate: Bool) -> String? {
        let wav = AudioResampler.create16kWAVData(samples: Self.normalized(samples), sampleRate: 16000)
        let prompt = prompt ?? Self.prompt(context: nil)   // always bias towards the tech glossary
        var raw: String? = nil
        if useAccurate, let accurate, accurate.ready, duration <= 14 {
            raw = accurate.infer(wav, prompt: prompt, timeout: 8)
            if raw == nil { accurate.ready = false; accurate.start() }
        }
        if raw == nil, fast.ready {
            raw = fast.infer(wav, prompt: prompt, timeout: 6)
            if raw == nil { fast.ready = false; fast.start() }   // re-check / restart in background
        }
        if raw == nil { raw = viaCLI(wav, prompt: prompt) }
        return raw.map { Self.fixTerms(Self.clean($0, duration: duration), vocabulary: Self.vocabulary) }
    }

    private func viaCLI(_ wav: Data, prompt: String?) -> String? {
        guard let cli = cliBinary else { return nil }
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("wk_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try wav.write(to: tmp)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: cli)
            p.arguments = ["-m", fast.modelPath, "-f", tmp.path, "-nt", "--no-prints", "-sns", "-l", "en"]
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

    /// Boost quiet speech: scale so the loudest peak sits near -3 dBFS (max 12x gain).
    /// Soft-spoken audio otherwise reaches Whisper too faint and gets misheard.
    static func normalized(_ x: [Float]) -> [Float] {
        var peak: Float = 0
        for v in x { peak = max(peak, abs(v)) }
        guard peak > 0.0005, peak < 0.6 else { return x }
        let gain = min(12, 0.7 / peak)
        return x.map { $0 * gain }
    }

    // MARK: - Tech vocabulary

    /// Terms Whisper should expect. Sent as the prompt (biases recognition) and used to
    /// fix casing afterwards. Users can add their own in Settings.
    public static let defaultVocabulary = [
        "Vue.js", "Vuex", "Pinia", "Nuxt", "React", "Next.js", "Node.js", "Angular", "TypeScript", "JavaScript",
        ".NET", ".NET Core", "ASP.NET Core", "C#", "BFF", "frontend", "backend", "state management",
        "REST API", "GraphQL", "microservices", "Kubernetes", "Docker", "Azure", "AWS", "CI/CD",
        "Redis", "Kafka", "SQL Server", "PostgreSQL", "MongoDB", "Entity Framework", "Webpack", "Vite", "GitHub", "GitHub Actions"
    ]

    /// Default terms + the user's own (Settings → "Your tech terms", comma separated)
    public static var vocabulary: [String] {
        let custom = (UserDefaults.standard.string(forKey: "wk.vocab") ?? "")
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return custom + defaultVocabulary.filter { d in !custom.contains { $0.caseInsensitiveCompare(d) == .orderedSame } }
    }

    /// Prompt for Whisper: a glossary (biases it towards these spellings) + recent context
    public static func prompt(context: String?) -> String {
        let glossary = "Glossary: " + vocabulary.prefix(45).joined(separator: ", ") + "."
        guard let context, !context.isEmpty else { return glossary }
        return glossary + " " + String(context.suffix(150))
    }

    /// Common mis-hearings of tech terms → correct form (case-insensitive, whole words)
    private static let corrections: [(String, String)] = [
        ("\\b(?:vue|view|viewed|vu|voo|vew|viu)[\\s-]?(?:\\.|dot)?\\s?(?:js|jas|jay\\s?s|j\\.s\\.?)(?=\\W|$)", "Vue.js"),
        ("\\b(?:vue|view|vu|voo|vew)[\\s-]?(?:x|ex|eggs)\\b", "Vuex"),
        ("\\bnuxt\\s?(?:\\.|dot)?\\s?js\\b", "Nuxt"),
        ("\\bnext\\s?(?:\\.|dot)\\s?js\\b|\\bnext\\s?js\\b", "Next.js"),
        ("\\bnode\\s?(?:\\.|dot)?\\s?js\\b|\\bnod\\.js\\b", "Node.js"),
        ("\\basp\\s?(?:\\.|dot)\\s?net\\b", "ASP.NET"),
        ("(?:\\bdot\\s?net\\b|(?<![A-Za-z])\\.\\s?net\\b|\\bdotnet\\b)", ".NET"),
        ("\\bc\\s?(?:sharp|hash)\\b", "C#"),
        ("(?<![.\\w])net\\s?(?:core|court|currency|cor)\\b", ".NET Core"),
        ("\\b(?:jithub|git\\s?hub)\\b", "GitHub"),
        ("\\b(?:vux|vuix|vuexx|vue\\s?ex|viewx|vooks|vuks|vueks|vucks|vooex)\\b", "Vuex"),
        ("\\b(?:views?|ux|vue)(?=\\s+(?:for state|to pinia|store\\b))", "Vuex"),     // "with view for state management"
        ("(?<=\\.NET Core and )c\\b|(?<=\\.NET and )c\\b", "C#"),
        ("\\bgraph\\s?qls\\b", "GraphQL"),
        ("\\bres(?=\\s+(?:and|or|api|apis)\\b)", "REST"),
        ("\\b(?:nod|node)\\.\\s?js\\b", "Node.js"),
        ("\\b(?:readies|reddis|redis's)\\b", "Redis"),
        ("\\bb\\.?\\s?f\\.?\\s?f\\b\\.?", "BFF"),
        ("\\bgraph\\s?q\\.?\\s?l\\b|\\bgraph\\s?(?:cool|kyuel)\\b", "GraphQL"),
        ("\\btype\\s?script\\b", "TypeScript"),
        ("\\bjava\\s?script\\b", "JavaScript"),
        ("\\b(?:kuber\\s?netes|cuber\\s?netes|kubernetis|kuber\\s?nets)\\b", "Kubernetes"),
        ("\\b(?:pinya|piniya|penia|pinea)\\b", "Pinia"),
        ("\\bfront\\s?-?\\s?end\\b", "frontend"),
        ("\\bback\\s?-?\\s?end\\b", "backend"),
        ("\\bci\\s?[-/]?\\s?cd\\b|\\bc\\.i\\.\\s?c\\.d\\.", "CI/CD"),
        ("\\bpostgres\\s?(?:ql|sql)\\b", "PostgreSQL"),
        ("\\bmongo\\s?d\\.?b\\b", "MongoDB"),
        ("\\bredis\\b|\\bradius cache\\b", "Redis"),
    ]

    /// Apply corrections, then the canonical casing of every vocabulary term
    public static func fixTerms(_ text: String, vocabulary: [String]) -> String {
        var s = text
        for (pattern, replacement) in corrections {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
        }
        for term in vocabulary where term.count > 1 && term.rangeOfCharacter(from: .letters) != nil {
            let escaped = NSRegularExpression.escapedPattern(for: term)
            let pattern = (term.first!.isLetter ? "\\b" : "") + escaped + (term.last!.isLetter || term.last!.isNumber ? "\\b" : "")
            s = s.replacingOccurrences(of: pattern, with: term, options: [.regularExpression, .caseInsensitive])
        }
        return s
    }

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
