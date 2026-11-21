import AppKit
import PDFKit
import Vision
import UniformTypeIdentifiers

// ─────────────────────────────────────────────
// Session context
//
// What the user tells Who Knows before (or during) a call: their resume,
// the job description, company notes, anything readable — plus typed notes.
// Every file is turned into plain text on this Mac (PDFKit, Apple Vision OCR,
// AppKit document readers, a small Office XML reader), and the combined text
// is sent with every AI request so answers are about *this* candidate and
// *this* role. It lasts for the app session; the last one is kept on disk so
// it can be reused next launch.
// ─────────────────────────────────────────────

struct ContextItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var kind: String          // "PDF", "Word", "Excel", "Image", "Slides", "Text"
    var text: String
    var note: String? = nil   // e.g. "Read with OCR", "Trimmed to 15,000 characters"
}

@MainActor
final class SessionContext: ObservableObject {
    static let shared = SessionContext()

    @Published private(set) var items: [ContextItem] = []
    @Published var notes: String = "" { didSet { save() } }
    /// Files being read right now (names)
    @Published private(set) var reading: [String] = []
    @Published var lastError: String? = nil

    /// Max characters of context sent with each request (~12k tokens)
    static let maxTotalChars = 48_000
    static let maxPerFileChars = 24_000

    private let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhoKnows", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session-context.json")
    }()

    private init() { load() }

    var isEmpty: Bool { items.isEmpty && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var summary: String {
        var parts: [String] = []
        if !items.isEmpty { parts.append("\(items.count) file\(items.count == 1 ? "" : "s")") }
        if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("notes") }
        return parts.isEmpty ? "No context" : parts.joined(separator: " + ")
    }

    /// The block sent to the AI with every request ("" when there is no context)
    var promptBlock: String {
        guard !isEmpty else { return "" }
        var out = ""
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { out += "## Notes from the user about this session\n\(n)\n\n" }
        for item in items {
            out += "## \(item.kind): \(item.name)\n\(item.text)\n\n"
        }
        if out.count > Self.maxTotalChars { out = String(out.prefix(Self.maxTotalChars)) + "\n[…context trimmed]" }
        return out
    }

    // MARK: - Editing

    func remove(_ item: ContextItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clearAll() {
        items.removeAll()
        notes = ""
        lastError = nil
        save()
    }

    /// Read files (any mix of PDF, Word, Excel, slides, images, text) and add them
    func add(_ urls: [URL]) {
        lastError = nil
        for url in urls {
            let name = url.lastPathComponent
            if let reason = Self.rejectReason(url) {
                lastError = "\(name): \(reason)"
                continue
            }
            reading.append(name)
            Task.detached(priority: .userInitiated) {
                let result = Self.extract(url)
                await MainActor.run {
                    self.reading.removeAll { $0 == name }
                    switch result {
                    case .success(var item):
                        if item.text.count > Self.maxPerFileChars {
                            item.text = String(item.text.prefix(Self.maxPerFileChars))
                            item.note = [item.note, "Trimmed to \(Self.maxPerFileChars / 1000)k characters"].compactMap { $0 }.joined(separator: " · ")
                        }
                        self.items.removeAll { $0.name == item.name }   // re-upload replaces
                        self.items.append(item)
                        self.save()
                    case .failure(let err):
                        self.lastError = "\(name): \(err.message)"
                    }
                }
            }
        }
    }

    // MARK: - Persistence (last context, offered again next launch)

    private struct Saved: Codable { var items: [ContextItem]; var notes: String }

    /// Dev snapshots only: show sample content without touching the saved context
    private var previewMode = false
    func showPreview(items: [ContextItem], notes: String) {
        previewMode = true
        self.items = items
        self.notes = notes
    }

    private func save() {
        guard !previewMode else { return }
        guard let data = try? JSONEncoder().encode(Saved(items: items, notes: notes)) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        items = s.items
        notes = s.notes
    }

    // MARK: - File types

    static let openPanelTypes: [UTType] = [
        .pdf, .image, .plainText, .text, .rtf, .rtfd, .html, .commaSeparatedText, .tabSeparatedText, .json, .xml, .yaml,
        .sourceCode, .spreadsheet, .presentation
    ] + ["docx", "doc", "odt", "xlsx", "xls", "pptx", "md", "markdown"].compactMap { UTType(filenameExtension: $0) }

    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "csv", "tsv", "json", "xml", "yaml", "yml", "log", "ini", "toml",
        "swift", "js", "ts", "jsx", "tsx", "vue", "py", "java", "kt", "cs", "go", "rb", "php", "c", "cpp", "h",
        "sql", "sh", "css", "scss", "tex"
    ]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp"]
    private static let richExtensions: Set<String> = ["docx", "doc", "rtf", "rtfd", "odt", "html", "htm", "webarchive"]

    nonisolated static func rejectReason(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ["app", "dmg", "pkg", "exe", "msi", "dylib", "so", "bin", "zip", "rar", "7z", "iso"].contains(ext) {
            return "apps, installers and archives can't be used as context"
        }
        if ["pages", "numbers", "key"].contains(ext) {
            return "export it as PDF (File › Export To › PDF) and add that instead"
        }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 40_000_000 {
            return "file is larger than 40 MB"
        }
        return nil
    }

    // MARK: - Extraction (runs off the main thread)

    struct ExtractError: Error { let message: String }

    nonisolated static func extract(_ url: URL) -> Result<ContextItem, ExtractError> {
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent
        if let reason = rejectReason(url) { return .failure(ExtractError(message: reason)) }
        func done(_ kind: String, _ text: String, note: String? = nil) -> Result<ContextItem, ExtractError> {
            let clean = text.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2 else { return .failure(ExtractError(message: "no readable text found")) }
            return .success(ContextItem(name: name, kind: kind, text: clean, note: note))
        }

        if ext == "pdf" {
            guard let doc = PDFDocument(url: url) else { return .failure(ExtractError(message: "couldn't open the PDF")) }
            let text = doc.string ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count > 80 { return done("PDF", text) }
            // Scanned PDF — OCR the pages
            var pages: [String] = []
            for i in 0..<min(doc.pageCount, 15) {
                guard let page = doc.page(at: i) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let scale: CGFloat = 2
                let img = page.thumbnail(of: NSSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
                if let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) { pages.append(ocr(cg)) }
            }
            return done("PDF", pages.joined(separator: "\n\n"), note: "Read with OCR")
        }
        if imageExtensions.contains(ext) {
            guard let img = NSImage(contentsOf: url), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return .failure(ExtractError(message: "couldn't open the image"))
            }
            return done("Image", ocr(cg), note: "Read with OCR")
        }
        if ["xlsx", "xlsm"].contains(ext) { return done("Excel", xlsxText(url)) }
        if ext == "pptx" { return done("Slides", pptxText(url)) }
        if richExtensions.contains(ext) {
            do {
                let attr = try NSAttributedString(url: url, options: [:], documentAttributes: nil)
                return done(ext == "docx" || ext == "doc" || ext == "odt" ? "Word" : "Document", attr.string)
            } catch {
                return .failure(ExtractError(message: "couldn't read this document"))
            }
        }
        // Plain text (known extensions, or anything that decodes as text)
        if let data = try? Data(contentsOf: url) {
            if let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
               textExtensions.contains(ext) || !s.contains("\u{0}") {
                return done("Text", s)
            }
        }
        return .failure(ExtractError(message: "this file type can't be read"))
    }

    /// On-device text recognition (Apple Vision)
    nonisolated static func ocr(_ source: CGImage) -> String {
        // Flatten onto white (transparent PNGs read as black-on-black) and enlarge small images
        var image = source
        let scale: CGFloat = max(source.width, source.height) < 1600 ? 2 : 1
        let w = Int(CGFloat(source.width) * scale), h = Int(CGFloat(source.height) * scale)
        if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.interpolationQuality = .high
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            if let flat = ctx.makeImage() { image = flat }
        }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    // MARK: - Office Open XML (xlsx / pptx are zip files of XML)

    nonisolated private static func unzip(_ url: URL, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = [args[0], url.path] + args.dropFirst()   // e.g. unzip -p file.xlsx xl/sharedStrings.xml
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    nonisolated private static func entries(_ url: URL, matching pattern: String) -> [String] {
        unzip(url, ["-Z1"]).split(separator: "\n").map(String.init)
            .filter { $0.range(of: pattern, options: .regularExpression) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    nonisolated private static func xmlUnescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    nonisolated private static func matches(_ pattern: String, in s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in
            (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        }
    }

    nonisolated static func xlsxText(_ url: URL) -> String {
        let shared = matches("<si>(.*?)</si>", in: unzip(url, ["-p", "xl/sharedStrings.xml"])).map { m in
            matches("<t[^>]*>(.*?)</t>", in: m[1]).map { xmlUnescape($0[1]) }.joined()
        }
        var out: [String] = []
        for (n, sheet) in entries(url, matching: "^xl/worksheets/sheet[0-9]+\\.xml$").enumerated() {
            out.append("Sheet \(n + 1):")
            let xml = unzip(url, ["-p", sheet])
            for row in matches("<row[^>]*>(.*?)</row>", in: xml) {
                let cells = matches("<c ([^>]*?)(?:/>|>(.*?)</c>)", in: row[1]).compactMap { c -> String? in
                    let attrs = c[1], body = c[2]
                    if attrs.contains("t=\"s\""), let v = matches("<v>(.*?)</v>", in: body).first?[1], let i = Int(v), i < shared.count {
                        return shared[i]
                    }
                    if attrs.contains("t=\"inlineStr\"") {
                        return matches("<t[^>]*>(.*?)</t>", in: body).map { xmlUnescape($0[1]) }.joined()
                    }
                    return matches("<v>(.*?)</v>", in: body).first.map { xmlUnescape($0[1]) }
                }.filter { !$0.isEmpty }
                if !cells.isEmpty { out.append(cells.joined(separator: " | ")) }
            }
        }
        return out.joined(separator: "\n")
    }

    nonisolated static func pptxText(_ url: URL) -> String {
        entries(url, matching: "^ppt/slides/slide[0-9]+\\.xml$").enumerated().map { n, slide in
            let xml = unzip(url, ["-p", slide])
            let paras = matches("<a:p>(.*?)</a:p>", in: xml).map { p in
                matches("<a:t>(.*?)</a:t>", in: p[1]).map { xmlUnescape($0[1]) }.joined()
            }.filter { !$0.isEmpty }
            return "Slide \(n + 1):\n" + paras.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
