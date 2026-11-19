import Foundation

// ─────────────────────────────────────────────
// Answer Structure for the Sleek New UI
// ─────────────────────────────────────────────
public struct AnswerModel: Equatable {
    public var sayThis: String
    public var keyPoints: [String]
    public var likelyFollowUp: String

    public init(sayThis: String, keyPoints: [String] = [], likelyFollowUp: String = "") {
        self.sayThis = sayThis
        self.keyPoints = keyPoints
        self.likelyFollowUp = likelyFollowUp
    }
}

// ─────────────────────────────────────────────
// Teaching Brain — Live AI Engine (Gemini 2.0 Flash)
// ─────────────────────────────────────────────

public class TeachingBrain {

    public var geminiAPIKey: String = ""
    public var currentSubject: String = "General"
    public var answerLength: String = "Medium" // "Short", "Medium", "Detailed"

    private let systemPrompt = """
    You are an invisible, expert interview and teaching co-pilot.
    When a question or prompt is asked, return a JSON object with:
    {
      "sayThis": "A 1-2 sentence high-impact elevator pitch to say out loud immediately.",
      "keyPoints": [
        "1-sentence key point covering architecture/code/method.",
        "1-sentence key point covering scale/storage/mechanics.",
        "1-sentence key point covering trade-offs/edge cases."
      ],
      "likelyFollowUp": "The most probable next question the interviewer or student will ask."
    }
    Be direct, concise, and structured. No conversational intro or outro. Output raw valid JSON only.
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

    /// Get structured answer for the UI cards
    public func getStructuredAnswer(question: String, context: String = "", refinement: String = "standard") async -> AnswerModel {
        if !geminiAPIKey.isEmpty {
            do {
                return try await callGeminiStructured(question: question, context: context, refinement: refinement)
            } catch {
                print("⚠️ Gemini API call failed: \(error.localizedDescription), using offline structured engine.")
            }
        }
        return generateOfflineStructuredAnswer(question: question, refinement: refinement)
    }

    /// Plain-English instruction for each refinement button in the UI
    private func refinementInstruction(_ refinement: String) -> String {
        switch refinement {
        case "shorter": return "Make the answer much shorter: one crisp sentence for sayThis and at most 2 key points."
        case "example": return "Ground the answer in one concrete, real-world example."
        case "deeper": return "Go deeper: more technical detail, trade-offs and edge cases."
        case "code": return "Include a short code snippet or pseudo-code inside the key points."
        default: return "Give the standard answer."
        }
    }

    // ── Real Gemini API Integration ──
    private func callGeminiStructured(question: String, context: String, refinement: String) async throws -> AnswerModel {
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent"
        guard let url = URL(string: endpoint) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(geminiAPIKey, forHTTPHeaderField: "x-goog-api-key")

        let contextBlock = context.isEmpty ? "" : "Conversation so far:\n\(context)\n\n"
        let promptText = "\(contextBlock)Question to answer: \"\(question)\"\nInstruction: \(refinementInstruction(refinement))\nSubject: \(currentSubject). Length: \(answerLength).\nReturn valid JSON with sayThis, keyPoints, likelyFollowUp."

        let requestBody: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": promptText]]
                ]
            ],
            "generationConfig": [
                "maxOutputTokens": 300,
                "temperature": 0.2,
                "response_mime_type": "application/json"
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            let errorText = String(data: data, encoding: .utf8) ?? "Unknown HTTP error"
            throw NSError(domain: "GeminiAPI", code: 2, userInfo: [NSLocalizedDescriptionKey: errorText])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let firstPart = parts.first,
              let rawText = firstPart["text"] as? String else {
            throw NSError(domain: "GeminiAPI", code: 3, userInfo: [NSLocalizedDescriptionKey: "Malformed Gemini response"])
        }

        // Parse JSON
        if let parsedData = rawText.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: parsedData) as? [String: Any] {
            let say = obj["sayThis"] as? String ?? "Focus on the core concept and explain the fundamentals first."
            let points = obj["keyPoints"] as? [String] ?? []
            let followUp = obj["likelyFollowUp"] as? String ?? "Can you explain trade-offs and edge cases?"
            return AnswerModel(sayThis: say, keyPoints: points, likelyFollowUp: followUp)
        }

        return AnswerModel(sayThis: rawText, keyPoints: [], likelyFollowUp: "")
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
