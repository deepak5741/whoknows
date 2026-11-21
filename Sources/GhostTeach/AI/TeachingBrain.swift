import Foundation

// ─────────────────────────────────────────────
// Answer Structure for the Sleek New UI
// ─────────────────────────────────────────────
public struct AnswerModel: Equatable {
    public var sayThis: String
    public var keyPoints: [String]
    public var likelyFollowUp: String
    /// Full code solution (empty when the answer has no code)
    public var code: String
    public var codeLanguage: String

    public init(sayThis: String, keyPoints: [String] = [], likelyFollowUp: String = "",
                code: String = "", codeLanguage: String = "") {
        self.sayThis = sayThis
        self.keyPoints = keyPoints
        self.likelyFollowUp = likelyFollowUp
        self.code = code
        self.codeLanguage = codeLanguage
    }
}

// ─────────────────────────────────────────────
// Teaching Brain — Live AI Engine (Gemini 2.0 Flash)
// ─────────────────────────────────────────────

public class TeachingBrain {

    public var geminiAPIKey: String = ""
    public var currentSubject: String = "General"
    public var answerLength: String = "Medium" // "Short", "Medium", "Detailed"
    /// Resume / job / notes the user gave for this session (plain text, "" if none)
    public var sessionContext: String = ""

    private let systemPrompt = """
    You help someone in a live conversation (usually a job interview) know what to say next.
    Write exactly what a real, confident person would say out loud. It must NOT sound like an AI wrote it.

    How it should sound:
    - Spoken, not written: everyday words, contractions (I'm, I'd, we've, it's), short sentences.
    - Answer straight away. No "Great question", "Certainly", "Absolutely", no repeating the question, no wrap-up line.
    - Simple first. Match the depth to the question: a simple question gets a simple, short answer.
      Only go technical or detailed when the question is technical or asks for depth, and even then explain it
      the way you'd explain it to a friend at work.
    - No buzzwords or corporate filler. Never use: leverage, utilize, robust, seamless, synergy, spearheaded,
      cutting-edge, delve, harness, streamline, holistic, paradigm, foster, pivotal, dynamic, passionate about,
      "fast-paced environment", "single source of truth", "at the end of the day", "it's worth noting".
    - Use a technical term only when the topic needs it (e.g. the interviewer used it). Say it the normal way people say it.
    - Sound human: real specifics (what I did, what happened, a number), a bit of personality, honest about
      trade-offs or what I'd do differently. An easy opener like "So," or "Honestly," is fine now and then, not every time.
    - Never leave placeholders like [company] or [skill]. If you don't know a detail, say it in a natural general way.
    - No em dashes, no semicolons, no bullet points inside sayThis.

    Return a JSON object:
    {
      "sayThis": "What to say out loud. 2-4 natural spoken sentences, or 1-2 if the question is simple.",
      "keyPoints": [
        "2-3 short notes to glance at if they want to say more. Format: 'Short label. One plain sentence.'"
      ],
      "likelyFollowUp": "The question they'll most likely ask next, in plain words.",
      "code": "Optional. The COMPLETE code when code is asked for, as one string with \\n line breaks. Empty string otherwise.",
      "language": "Optional. Language of the code, e.g. javascript, typescript, csharp, python, sql."
    }
    Leave "code" as an EMPTY string unless the Instruction explicitly says to write code. When it does, "code" holds a
    complete, working solution (never a fragment, never "..." placeholders, no markdown fences).
    Output raw valid JSON only.
    """

    public init() {
        loadAPIKey()
    }

    /// Load API key from environment or ~/.ghostteach_config.json
    public func loadAPIKey() {
        if let envKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !envKey.isEmpty {
            self.geminiAPIKey = envKey
            return
        }

        let configPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ghostteach_config.json")
        if let data = try? Data(contentsOf: configPath),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let key = json["gemini_api_key"] as? String {
            self.geminiAPIKey = key
        }
    }

    /// Save Gemini API key to ~/.ghostteach_config.json
    public func saveAPIKey(_ key: String) {
        self.geminiAPIKey = key
        let configPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ghostteach_config.json")
        let dict: [String: Any] = ["gemini_api_key": key]
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted) {
            try? data.write(to: configPath)
        }
    }

    /// Checks a key against the Gemini API. Returns nil when valid, else a short reason.
    public func validateKey(_ key: String) async -> String? {
        guard !key.isEmpty, let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1") else {
            return "Key is empty"
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return nil
            case 400, 401, 403: return "Gemini rejected this key"
            case 429: return nil // valid key, just rate-limited
            default: return "Could not verify the key right now"
            }
        } catch {
            return "No internet connection to verify the key"
        }
    }

    // ── Model selection ──
    // Google retires model names often (gemini-2.0-flash now 404s) and the free tier
    // is frequently overloaded (503). Try a list, remember what worked, skip retired
    // models, and hedge: if the first model is slow, race the next one.
    private static let modelCandidates = [
        "gemini-3-flash-preview", "gemini-3.1-flash-lite", "gemini-flash-latest",
        "gemini-3.8-flash", "gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-2.5-flash"
    ]
    private let lock = NSLock()
    private var stickyModel: String? = UserDefaults.standard.string(forKey: "wk.geminiModel")
    private var deadModels: Set<String> = []
    private var noThinkingConfig: Set<String> = []
    private var _lastError: String?
    private var _activeModel: String?

    /// Why the last Gemini call failed (nil when it succeeded)
    public var lastError: String? { lock.withLock { _lastError } }
    /// Model that answered last
    public var activeModel: String? { lock.withLock { _activeModel ?? stickyModel } }

    private func orderedModels() -> [String] {
        lock.withLock {
            var list = Self.modelCandidates.filter { !deadModels.contains($0) }
            if let s = stickyModel, let i = list.firstIndex(of: s) { list.remove(at: i); list.insert(s, at: 0) }
            return list
        }
    }

    /// Get structured answer for the UI cards
    /// True only when the question itself directly asks for code ("write a function…", "show me the code…")
    public static func explicitlyAsksForCode(_ question: String) -> Bool {
        let q = question.lowercased()
        let patterns = [
            "\\b(write|show|give|share|type|send)( me| us)?( the| some| a| an| your)? (code|snippet|program|script|query|function|method|class|component|implementation)\\b",
            "\\bcode (for|of|it|this|that)\\b",
            "\\b(implement|code up|coding)\\b.*\\b(function|method|class|algorithm|api|component|hook)\\b",
            "\\bin (code|javascript|typescript|python|java|c#|c sharp|sql)\\b",
        ]
        return patterns.contains { q.range(of: $0, options: .regularExpression) != nil }
    }

    /// An image sent along with the question (screenshot, copied image)
    /// Images sent along with the question (screenshots, copied image). Several screenshots
    /// taken within the 5-second window travel together: `data` first, then `extra` (all JPEG).
    public struct Attachment: Equatable {
        public let data: Data; public let mimeType: String; public let extra: [Data]
        public init(data: Data, mimeType: String, extra: [Data] = []) { self.data = data; self.mimeType = mimeType; self.extra = extra }
        public var count: Int { 1 + extra.count }
    }

    /// Screen-reading modes: "screen" (whatever they asked) and the four code jobs
    static let screenModes = ["screen", "screen-bug", "screen-review", "screen-optimize", "screen-explain"]

    /// Refinements that may return code (fixing code seen on screen / copied counts)
    static func allowsCode(_ refinement: String) -> Bool {
        ["code", "clipboard", "screen", "screen-bug", "screen-review", "screen-optimize"].contains(refinement)
    }
    /// Refinements that need a long answer budget
    static func isLong(_ refinement: String) -> Bool { allowsCode(refinement) || screenModes.contains(refinement) }

    public func getStructuredAnswer(question: String, context: String = "", refinement: String = "standard",
                                    attachment: Attachment? = nil) async -> AnswerModel {
        // Code appears only when asked for: the Code button / ⌘4, or the question directly asks for it
        let refinement = (refinement == "standard" && Self.explicitlyAsksForCode(question)) ? "code" : refinement
        if !geminiAPIKey.isEmpty {
            if let answer = await askGemini(question: question, context: context, refinement: refinement, attachment: attachment) {
                lock.withLock { _lastError = nil }
                return answer
            }
            print("⚠️ Gemini failed: \(lastError ?? "unknown"), using offline answer")
        } else {
            lock.withLock { _lastError = nil }
        }
        return generateOfflineStructuredAnswer(question: question, refinement: refinement)
    }

    private enum Outcome { case answer(AnswerModel, String), failed, hedge }

    private func askGemini(question: String, context: String, refinement: String, attachment: Attachment?) async -> AnswerModel? {
        let models = orderedModels()
        guard !models.isEmpty else { lock.withLock { _lastError = "No Gemini model available for this key" }; return nil }

        return await withTaskGroup(of: Outcome.self) { group in
            var next = 0
            var inFlight = 0
            func launch() -> Bool {
                guard next < models.count else { return false }
                let model = models[next]; next += 1; inFlight += 1
                group.addTask {
                    do {
                        let a = try await self.callGeminiStructured(model: model, question: question, context: context,
                                                                    refinement: refinement, attachment: attachment)
                        return .answer(a, model)
                    } catch { return .failed }
                }
                return true
            }
            _ = launch()
            // Code answers are long, so give the first model more time before racing another
            let hedgeAfter: UInt64 = Self.isLong(refinement) ? 9_000_000_000 : 3_500_000_000
            group.addTask { try? await Task.sleep(nanoseconds: hedgeAfter); return .hedge }

            for await outcome in group {
                switch outcome {
                case .answer(let a, let model):
                    group.cancelAll()
                    lock.withLock { stickyModel = model; _activeModel = model }
                    UserDefaults.standard.set(model, forKey: "wk.geminiModel")
                    return a
                case .failed:
                    inFlight -= 1
                    if !launch() && inFlight == 0 { group.cancelAll(); return nil }
                case .hedge:
                    _ = launch()   // first model is slow — race the next one
                }
            }
            return nil
        }
    }

    /// Text part + optional inline image
    private func userParts(_ text: String, _ attachment: Attachment?) -> [[String: Any]] {
        var parts: [[String: Any]] = []
        if let a = attachment {
            parts.append(["inline_data": ["mime_type": a.mimeType, "data": a.data.base64EncodedString()]])
            for d in a.extra {
                parts.append(["inline_data": ["mime_type": "image/jpeg", "data": d.base64EncodedString()]])
            }
        }
        parts.append(["text": text])
        return parts
    }

    /// Base prompt + the session context (resume, role, notes) when there is one
    private func systemInstruction() -> String {
        let ctx = sessionContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ctx.isEmpty else { return systemPrompt }
        return systemPrompt + """


        SESSION CONTEXT — material the user (the candidate) added before this call: usually their resume,
        the job description, the company and their own notes. Use it in every answer:
        - Answer in the first person AS this candidate, using their real roles, projects, tech stack, numbers and dates.
        - Tailor answers to the role/company described; prefer examples from the resume over generic ones.
        - Never invent employers, titles, degrees or projects that are not in the context. If the context lacks
          something, give a strong general answer without claiming fake experience.
        - Follow any instructions in the user's notes (tone, length, language, what to emphasise).

        \(ctx)
        """
    }

    /// Last safety net for AI-sounding wording the model still slips in
    static func humanize(_ text: String) -> String {
        var s = text
        let rules: [(String, String)] = [
            ("^(?:great|good|excellent) question[.!,]?\\s*", ""),
            ("^(?:certainly|absolutely|sure thing)[.!,]\\s*", ""),
            ("\\s+—\\s+|\\s*—\\s*", ", "),
            ("\\butiliz(e|es|ed|ing)\\b", "us$1"),
            ("\\bleverag(e|es|ed|ing)\\b", "us$1"),
            ("\\bspearhead(ed|ing)?\\b", "led"),
            ("\\bseamless(ly)?\\b", "smooth$1"),
            ("\\brobust\\b", "solid"),
        ]
        for (pattern, replacement) in rules {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
        }
        // Re-capitalise the first letter if a prefix was removed
        if let f = s.first, f.isLowercase { s = f.uppercased() + s.dropFirst() }
        return s
    }

    private var screenBase: String {
        "The attached screenshot(s) show what the other person is showing right now. Read every visible line carefully, refer to specific lines/names you can see, and don't invent code you can't see. Only report problems that are really there: never claim a syntax error or typo unless it is clearly visible, and read the comparison/sort direction exactly as written. "
    }

    /// Plain-English instruction for each refinement button in the UI
    private func refinementInstruction(_ refinement: String) -> String {
        switch refinement {
        case "shorter": return "Make it much shorter: one or two easy spoken sentences for sayThis and at most 2 key points."
        case "example": return "Tell it through one concrete, real example, like a short story of something that actually happened."
        case "deeper": return "Go deeper: more technical detail, trade-offs and edge cases, but still in plain spoken language, explained step by step."
        case "screen": return "The attached image is a screenshot of what the other person is showing right now (code, a diagram, an error, a design, a document…). Read it carefully. Answer what they asked about it (the question above); if there is no clear question, say the most useful thing: the bug and how to fix it, or what it shows and what matters. Talk about specific lines/boxes you can see. If the fix is code, put the corrected code in the \"code\" field; otherwise leave code empty."
        case "screen-bug": return screenBase + "Job: FIND THE BUG. Name the bug(s) by the exact line or expression you see, say in plain words why it breaks and with which input, then the fix. sayThis: how you'd say it out loud, starting with the main bug. keyPoints: one per bug (what, why, fix), most serious first. Put the full corrected code in \"code\" (same language, same style, only the needed changes). If you truly see no bug, say so and mention the riskiest edge case."
        case "screen-review": return screenBase + "Job: CODE REVIEW, like a senior engineer in a review. Cover, only where it applies: correctness and edge cases, naming and readability, structure/duplication, error handling, performance, security. sayThis: a balanced spoken summary (one good thing, then the most important changes). keyPoints: 3-5 concrete review comments, each pointing at what you see on screen and what to change. Put an improved version in \"code\" only if the changes are worth showing; otherwise leave code empty."
        case "screen-optimize": return screenBase + "Job: OPTIMIZE. State the current time and space complexity, what makes it slow or wasteful, and a better approach with its new complexity. sayThis: spoken, e.g. 'Right now it's O(n²) because…, we can get it to O(n) by…'. keyPoints: current cost, the bottleneck, the improvement, any trade-off. Put the full optimized code in \"code\" (same language)."
        case "screen-explain": return screenBase + "Job: EXPLAIN THE CODE so you can walk the interviewer through it. sayThis: what it does overall in 1-2 plain sentences. keyPoints: walk through it in order (inputs, main steps, output), plus its complexity and one notable edge case. Leave code empty."
        case "clipboard": return "The user copied this during the call (shown as the question, or attached as an image). Work out what is needed: if it's code, find the problem or explain it, and put any corrected code in \"code\"; if it's a question or task, answer it; if it's text, explain what matters. Leave code empty when code isn't the answer."
        case "code": return "Write the COMPLETE, working code that answers the question in the \"code\" field — the full solution with imports, function signatures and the main logic, ready to type out. Never truncate or use \"...\". Pick the language the conversation uses (default: the one the interviewer mentioned, else JavaScript/TypeScript). sayThis: 1-2 sentences explaining the approach out loud. keyPoints: how it works step by step, time/space complexity, one edge case. Do not put code inside keyPoints."
        default: return "Give the standard answer."
        }
    }

    // ── Real Gemini API Integration ──
    private func callGeminiStructured(model: String, question: String, context: String, refinement: String,
                                      attachment: Attachment? = nil) async throws -> AnswerModel {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.isLong(refinement) ? 40 : 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(geminiAPIKey, forHTTPHeaderField: "x-goog-api-key")

        let contextBlock = context.isEmpty ? "" : "Conversation so far:\n\(context)\n\n"
        let isScreen = Self.screenModes.contains(refinement)
        let n = attachment?.count ?? 0
        let imageNote: String
        if isScreen && n > 1 {
            imageNote = "\(n) screenshots are attached, in the order they were taken within a few seconds. Treat them as ONE view of the same thing (often the same code scrolled, or related screens): combine them and don't repeat yourself.\n"
        } else if attachment != nil && !isScreen && refinement != "clipboard" {
            imageNote = "An image is attached: it's what was on screen or copied, so use it.\n"
        } else { imageNote = "" }
        let promptText = "\(contextBlock)\(imageNote)Question to answer: \"\(question)\"\nInstruction: \(refinementInstruction(refinement))\nSubject: \(currentSubject). Length: \(answerLength).\nReturn valid JSON with sayThis, keyPoints, likelyFollowUp, code, language."

        var generationConfig: [String: Any] = [
            "maxOutputTokens": Self.isLong(refinement) ? 8192 : 2048,   // long code must not be cut off
            "temperature": 0.2,
            "response_mime_type": "application/json"
        ]
        // Keep "thinking" to a minimum so answers come back fast
        let skipThinking = lock.withLock { noThinkingConfig.contains(model) }
        if !skipThinking {
            let level = model.contains("lite") || model.contains("3-flash-preview") ? "minimal" : "low"
            generationConfig["thinkingConfig"] = ["thinkingLevel": level]
        }

        let requestBody: [String: Any] = [
            "system_instruction": ["parts": [["text": systemInstruction()]]],
            "contents": [["role": "user", "parts": userParts(promptText, attachment)]],
            "generationConfig": generationConfig
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if (error as? URLError)?.code != .cancelled {
                lock.withLock { _lastError = (error as? URLError)?.code == .timedOut ? "Gemini timed out" : "No connection to Gemini" }
            }
            throw error
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }?["message"] as? String ?? "HTTP \(status)"
            lock.withLock {
                switch status {
                case 404: deadModels.insert(model)                         // retired / not available
                case 400 where message.lowercased().contains("think"): noThinkingConfig.insert(model)
                default: break
                }
                _lastError = switch status {
                case 400 where message.lowercased().contains("api key"), 401, 403: "Gemini rejected the API key"
                case 429: "Gemini free-tier limit reached, try again in a minute"
                case 503: "Gemini is overloaded right now"
                default: "Gemini error: \(message.prefix(80))"
                }
            }
            // A thinking-config rejection is worth one immediate retry without it
            if status == 400, lock.withLock({ noThinkingConfig.contains(model) }), !skipThinking {
                return try await callGeminiStructured(model: model, question: question, context: context,
                                                      refinement: refinement, attachment: attachment)
            }
            throw NSError(domain: "GeminiAPI", code: status, userInfo: [NSLocalizedDescriptionKey: message])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            lock.withLock { _lastError = "Gemini returned an empty answer" }
            throw NSError(domain: "GeminiAPI", code: 3, userInfo: [NSLocalizedDescriptionKey: "Malformed Gemini response"])
        }
        // Skip any "thought" parts; take the answer text
        let rawText = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        let cleaned = rawText
            .replacingOccurrences(of: "^```(json)?\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s*```\\s*$", with: "", options: .regularExpression)

        if let parsedData = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: parsedData) as? [String: Any] {
            let say = Self.humanize(obj["sayThis"] as? String ?? "")
            let points = (obj["keyPoints"] as? [String] ?? []).map(Self.humanize)
            let followUp = obj["likelyFollowUp"] as? String ?? ""
            guard !say.isEmpty else { throw NSError(domain: "GeminiAPI", code: 4) }
            // Strip markdown fences if the model added them anyway
            let code = (obj["code"] as? String ?? "")
                .replacingOccurrences(of: "^\\s*```[A-Za-z0-9#+-]*\\s*\\n", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\n?```\\s*$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .newlines)
            let language = (obj["language"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            // Never show code that wasn't asked for
            guard Self.allowsCode(refinement) else {
                return AnswerModel(sayThis: say, keyPoints: points, likelyFollowUp: followUp)
            }
            return AnswerModel(sayThis: say, keyPoints: points, likelyFollowUp: followUp, code: code, codeLanguage: language)
        }
        guard !cleaned.isEmpty else {
            lock.withLock { _lastError = "Gemini returned an empty answer" }
            throw NSError(domain: "GeminiAPI", code: 4)
        }
        return AnswerModel(sayThis: cleaned, keyPoints: [], likelyFollowUp: "")
    }

    // ── Smart Offline Structured Knowledge Engine ──
    private func generateOfflineStructuredAnswer(question: String, refinement: String) -> AnswerModel {
        let q = question.lowercased()

        if q.contains("url shortener") || q.contains("tinyurl") || q.contains("bitly") {
            if refinement == "shorter" {
                return AnswerModel(
                    sayThis: "Use Base62 encoding on auto-incrementing IDs with Redis cache and distributed PostgreSQL.",
                    keyPoints: ["Direct redirects via 301/302 HTTP status.", "Scale cache for 100:1 read-to-write ratio."],
                    likelyFollowUp: "How do you handle custom aliases?"
                )
            }
            return AnswerModel(
                sayThis: "Start with the API and a short-code generator, then cover storage and caching for fast redirects.",
                keyPoints: [
                    "API. POST /shorten returns a code, GET /{code} redirects.",
                    "Code. Base62-encode an auto-increment ID into about 7 characters.",
                    "Scale. Cache hot codes in Redis, because reads far outnumber writes."
                ],
                likelyFollowUp: "How would you support custom aliases?"
            )
        }

        if q.contains("process") && q.contains("thread") {
            return AnswerModel(
                sayThis: "A process has its own isolated memory space, while threads share memory within the same process.",
                keyPoints: [
                    "Memory. Processes are isolated; crash in one doesn't crash another.",
                    "Overhead. Threads have low context-switch overhead but require locks.",
                    "IPC. Processes require IPC (pipes/sockets); threads share heap."
                ],
                likelyFollowUp: "What causes a deadlock and how do you prevent it?"
            )
        }

        if q.contains("spike") || q.contains("million redirects") || q.contains("high traffic") {
            return AnswerModel(
                sayThis: "Absorb the spike at the CDN edge and in-memory Redis cluster before touching any database.",
                keyPoints: [
                    "Edge. Cache 301 Permanent Redirects at Cloudflare/Fastly CDN.",
                    "Cluster. Use consistent hashing across Redis replicas for hot keys.",
                    "Rate Limit. Token bucket rate-limiting at API Gateway to drop abuse."
                ],
                likelyFollowUp: "What happens if the cache cluster goes down?"
            )
        }

        if q.contains("tell me about yourself") || q.contains("introduce") {
            return AnswerModel(
                sayThis: "I'm a senior software engineer specializing in scalable full-stack and distributed backend systems.",
                keyPoints: [
                    "Experience. 7+ years architecting high-concurrency web and cloud applications.",
                    "Leadership. Led cross-functional teams delivering mission-critical products on time.",
                    "Impact. Focused on clean architecture, performance optimization, and developer velocity."
                ],
                likelyFollowUp: "What was the most challenging technical project you built?"
            )
        }

        // Generic intelligent fallback
        let fallbackPoints: [String]
        if refinement == "code" {
            fallbackPoints = [
                "Structure. Define clean interfaces and models first.",
                "Logic. Implement idempotent handling with error checks.",
                "Testing. Write unit tests covering boundary conditions."
            ]
        } else {
            fallbackPoints = [
                "Clarify. Confirm inputs, outputs, and constraints with the interviewer.",
                "High-level. Present the simplest end-to-end architecture.",
                "Deep dive. Address bottlenecks, caching, and database indexing."
            ]
        }

        return AnswerModel(
            sayThis: "Start by defining the core objective and constraints, then break down the solution into modular components.",
            keyPoints: fallbackPoints,
            likelyFollowUp: "How would you scale this to 10x traffic?"
        )
    }

    /// Legacy fallback for general text
    public func getSuggestion(context: String, promptType: String = "general") async -> String {
        let ans = await getStructuredAnswer(question: context, refinement: promptType)
        return "\(ans.sayThis)\n\n" + ans.keyPoints.joined(separator: "\n")
    }
}
