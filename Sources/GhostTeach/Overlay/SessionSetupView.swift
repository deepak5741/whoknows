import SwiftUI
import AppKit
import UniformTypeIdentifiers

// ─────────────────────────────────────────────
// Session setup — the first screen when Who Knows opens (and after "End").
// Add a resume / job description / any readable file, and/or type notes.
// Everything here is sent with every AI request until the session ends.
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
struct SessionSetupView: View {
    @ObservedObject var vm: OverlayViewModel
    @ObservedObject private var ctx = SessionContext.shared
    @Environment(\.wk) private var t
    @State private var dropTargeted = false
    @State private var hoverUpload = false
    @FocusState private var notesFocused: Bool
    @State private var screenAllowed = ScreenPermission.granted

    /// Blue → violet, the one accent gradient on this screen
    private var gradient: LinearGradient {
        LinearGradient(colors: t.isDark ? [Color(hex: 0x8AB4FF), Color(hex: 0xB79CFF)]
                                        : [Color(hex: 0x1F5FD6), Color(hex: 0x7C3AED)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 620
            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        header
                        if wide {
                            HStack(alignment: .top, spacing: 12) {
                                uploadCard.frame(maxWidth: .infinity)
                                notesCard.frame(maxWidth: .infinity)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            uploadCard
                            notesCard
                        }
                        filesRow
                        callToolsCard
                        if let err = ctx.lastError {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 11.5)).foregroundColor(t.warn)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 12)
                }
                footer
            }
        }
    }

    // ── Screen + clipboard shortcuts, and the one-time macOS permission ──
    private var callToolsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "macwindow").font(.system(size: 12, weight: .semibold)).foregroundColor(t.accent)
                Text("During the call").font(.system(size: 12.5, weight: .semibold)).foregroundColor(t.text)
            }
            VStack(alignment: .leading, spacing: 5) {
                shortcutLine(.readScreen, "Read my screen: code, diagrams, errors they show you")
                shortcutLine(.askClipboard, "Answer about text or an image you copy during the call")
            }
            ScreenPermissionBox(allowed: $screenAllowed, compact: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(t.border, lineWidth: 1))
    }

    private func shortcutLine(_ action: ShortcutAction, _ text: String) -> some View {
        HStack(spacing: 8) {
            Text(keyLabel(action).isEmpty ? "—" : keyLabel(action))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundColor(t.text)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(t.chip))
            Text(text).font(.system(size: 12)).foregroundColor(t.text2)
        }
    }

    // ── Header ──

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(gradient)
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold))
                    .foregroundColor(t.isDark ? Color(hex: 0x0A0B0D) : .white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("What's this call about?")
                    .font(.system(size: 17, weight: .semibold)).foregroundColor(t.text)
                Text("Add your resume or the job details, and answers will sound like you, for this role.")
                    .font(.system(size: 12.5)).foregroundColor(t.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // ── Upload ──

    private var uploadCard: some View {
        Button(action: chooseFiles) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(gradient.opacity(dropTargeted || hoverUpload ? 0.28 : 0.18))
                    Image(systemName: dropTargeted ? "arrow.down.doc.fill" : "arrow.up.doc.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(gradient)
                }
                .frame(width: 46, height: 46)
                VStack(spacing: 3) {
                    Text(dropTargeted ? "Drop to add" : "Drop your resume or JD here")
                        .font(.system(size: 13.5, weight: .semibold)).foregroundColor(t.text)
                    (Text("or ").foregroundColor(t.text3) + Text("browse files").foregroundColor(t.accent).fontWeight(.medium))
                        .font(.system(size: 12))
                }
                HStack(spacing: 4) {
                    ForEach(["PDF", "DOCX", "XLSX", "PPTX", "PNG", "TXT"], id: \.self) { f in
                        Text(f).font(.system(size: 9.5, weight: .semibold, design: .rounded)).foregroundColor(t.text3)
                            .padding(.horizontal, 5).frame(height: 16)
                            .background(Capsule().fill(t.chip))
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 168)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(t.isDark ? Color.white.opacity(dropTargeted || hoverUpload ? 0.05 : 0.025)
                                   : Color.black.opacity(dropTargeted || hoverUpload ? 0.04 : 0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(dropTargeted ? AnyShapeStyle(gradient) : AnyShapeStyle(t.border),
                                  style: StrokeStyle(lineWidth: dropTargeted ? 1.5 : 1, dash: [6, 5]))
            )
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: dropTargeted)
            .animation(.easeOut(duration: 0.15), value: hoverUpload)
        }
        .buttonStyle(.plain)
        .onHover { hoverUpload = $0 }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in SessionContext.shared.add([url]) } }
                }
            }
            return true
        }
        .help("PDF, Word, Excel, PowerPoint, images or any text file")
    }

    // ── Typed context ──

    private let quickTags: [(String, String)] = [
        ("Role", "Role: "), ("Company", "Company: "), ("Round", "Interview round: "),
        ("Keep it short", "Keep answers short and simple."),
    ]

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tell it about the call").font(.system(size: 12.5, weight: .semibold)).foregroundColor(t.text)
                Spacer()
                Text("optional").font(.system(size: 11)).foregroundColor(t.text3)
            }
            ZStack(alignment: .topLeading) {
                if ctx.notes.isEmpty {
                    Text("e.g. Frontend role at Acme, final round with the CTO. Talk about my Vue.js and .NET BFF work.")
                        .font(.system(size: 12.5)).foregroundColor(t.text3)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $ctx.notes)
                    .font(.system(size: 12.5))
                    .foregroundColor(t.text)
                    .scrollContentBackground(.hidden)
                    .focused($notesFocused)
            }
            .frame(minHeight: 78, maxHeight: .infinity)
            HStack(spacing: 6) {
                ForEach(quickTags, id: \.0) { label, insert in
                    Button { addNote(insert) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 8.5, weight: .bold))
                            Text(label).font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(t.text2)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Capsule().fill(t.chip))
                        .overlay(Capsule().stroke(t.border, lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(minHeight: 168, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.input))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(notesFocused ? t.accent.opacity(0.7) : t.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { vm.onFocusWindow?(); notesFocused = true }
    }

    private func addNote(_ text: String) {
        vm.onFocusWindow?()
        if !ctx.notes.isEmpty && !ctx.notes.hasSuffix("\n") { ctx.notes += "\n" }
        ctx.notes += text
        notesFocused = true
    }

    // ── Added files ──

    @ViewBuilder private var filesRow: some View {
        if !ctx.items.isEmpty || !ctx.reading.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("ADDED").font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundColor(t.text3)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ctx.items) { item in fileChip(item) }
                        ForEach(ctx.reading, id: \.self) { name in
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("Reading \(name)…").font(.system(size: 12)).foregroundColor(t.text2).lineLimit(1)
                            }
                            .padding(.horizontal, 10).frame(height: 34)
                            .background(Capsule().fill(t.chip))
                        }
                    }
                }
            }
        }
    }

    private func fileChip(_ item: ContextItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(item.kind)).font(.system(size: 12, weight: .medium))
                .foregroundStyle(gradient)
                .frame(width: 24, height: 24)
                .background(Circle().fill(t.chip))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                    .lineLimit(1).truncationMode(.middle)
                Text(item.note ?? "\(item.kind) · ready")
                    .font(.system(size: 10.5)).foregroundColor(t.text3).lineLimit(1)
            }
            .frame(maxWidth: 180, alignment: .leading)
            Button { ctx.remove(item) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(t.text3)
                    .frame(width: 18, height: 18).background(Circle().fill(t.chip)).contentShape(Circle())
            }
            .buttonStyle(.plain).help("Remove")
        }
        .padding(.leading, 6).padding(.trailing, 8).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(t.border, lineWidth: 1))
        .help(item.note ?? "\(item.text.count.formatted()) characters read")
    }

    // ── Footer ──

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").font(.system(size: 10)).foregroundColor(t.text3)
            Text("Read on this Mac. Used only until you end the session.")
                .font(.system(size: 11.5)).foregroundColor(t.text3).lineLimit(1)
            Spacer(minLength: 8)
            if !ctx.isEmpty {
                Button("Clear all") { ctx.clearAll() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundColor(t.text2)
                    .padding(.horizontal, 6)
            }
            Button { vm.closeSessionSetup() } label: {
                HStack(spacing: 6) {
                    Text(ctx.isEmpty ? "Skip for now" : "Start session")
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(ctx.isEmpty ? t.text : (t.isDark ? Color(hex: 0x0A0B0D) : .white))
                .padding(.horizontal, 16).frame(height: 34)
                .background(
                    Capsule().fill(ctx.isEmpty ? AnyShapeStyle(t.chip) : AnyShapeStyle(gradient))
                )
                .overlay(Capsule().stroke(ctx.isEmpty ? t.border : .clear, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!ctx.reading.isEmpty)
            .opacity(ctx.reading.isEmpty ? 1 : 0.6)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Rectangle().fill(t.divider).frame(height: 1), alignment: .top)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "PDF": return "doc.richtext.fill"
        case "Word", "Document": return "doc.text.fill"
        case "Excel": return "tablecells.fill"
        case "Slides": return "rectangle.on.rectangle.angled.fill"
        case "Image": return "photo.fill"
        default: return "doc.plaintext.fill"
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = SessionContext.openPanelTypes
        panel.message = "Choose your resume, job description or any notes for this session"
        panel.prompt = "Add"
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)   // above the overlay
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in SessionContext.shared.add(urls) }
        }
    }
}
