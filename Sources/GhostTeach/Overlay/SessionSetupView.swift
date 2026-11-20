import SwiftUI
import AppKit
import UniformTypeIdentifiers

// ─────────────────────────────────────────────
// Session setup — shown when Who Knows opens.
// Add a resume / job description / any readable file, and/or type notes.
// Everything here is sent with every AI request until the app quits.
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
struct SessionSetupView: View {
    @ObservedObject var vm: OverlayViewModel
    @ObservedObject private var ctx = SessionContext.shared
    @Environment(\.wk) private var t
    @State private var dropTargeted = false
    @FocusState private var notesFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Set up this session").font(.system(size: 15, weight: .semibold)).foregroundColor(t.text)
                        Text("Add your resume, the job description or anything else about this call. Every answer will be tailored to it until you quit Who Knows.")
                            .font(.system(size: 12)).foregroundColor(t.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    dropZone
                    fileList
                    if let err = ctx.lastError {
                        Label(err, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11.5)).foregroundColor(t.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    notesBox
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            footer
        }
    }

    // ── Drop zone / file picker ──

    private var dropZone: some View {
        Button(action: chooseFiles) {
            HStack(spacing: 12) {
                Image(systemName: "doc.badge.plus").font(.system(size: 20, weight: .regular)).foregroundColor(t.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dropTargeted ? "Drop to add" : "Upload resume, job description or notes")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(t.text)
                    Text("Click to choose or drop files · PDF, Word, Excel, PowerPoint, images, text")
                        .font(.system(size: 11.5)).foregroundColor(t.text3)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(dropTargeted ? t.accent.opacity(0.12) : t.input))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(dropTargeted ? t.accent : t.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in SessionContext.shared.add([url]) } }
                }
            }
            return true
        }
    }

    @ViewBuilder private var fileList: some View {
        if !ctx.items.isEmpty || !ctx.reading.isEmpty {
            VStack(spacing: 6) {
                ForEach(ctx.items) { item in
                    HStack(spacing: 10) {
                        Image(systemName: icon(item.kind)).font(.system(size: 13)).foregroundColor(t.text2).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.system(size: 12.5, weight: .medium)).foregroundColor(t.text).lineLimit(1).truncationMode(.middle)
                            Text(([item.kind, "\(item.text.count.formatted()) characters read"] + [item.note].compactMap { $0 }).joined(separator: " · "))
                                .font(.system(size: 11)).foregroundColor(t.text3).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button { ctx.remove(item) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundColor(t.text3)
                                .frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Remove")
                    }
                    .padding(.horizontal, 10).frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.card))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(t.border, lineWidth: 1))
                }
                ForEach(ctx.reading, id: \.self) { name in
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small).frame(width: 18)
                        Text("Reading \(name)…").font(.system(size: 12.5)).foregroundColor(t.text2).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10).frame(height: 36)
                }
            }
        }
    }

    // ── Typed context ──

    private var notesBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Or type the context").font(.system(size: 12.5, weight: .medium)).foregroundColor(t.text2)
            ZStack(alignment: .topLeading) {
                if ctx.notes.isEmpty {
                    Text("e.g. Interview for Senior Frontend Engineer at Acme. Stack: Vue.js, Vuex, .NET Core BFF. Keep answers short and confident.")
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
            .frame(height: 74)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.input))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(notesFocused ? t.accent.opacity(0.7) : t.border, lineWidth: 1))
            .onTapGesture { vm.onFocusWindow?(); notesFocused = true }
        }
    }

    // ── Footer ──

    private var footer: some View {
        HStack(spacing: 10) {
            if !ctx.isEmpty {
                Button("Clear all") { ctx.clearAll() }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundColor(t.text3)
            }
            Spacer()
            Button { vm.closeSessionSetup() } label: {
                Text(ctx.isEmpty ? "Skip for now" : "Start session")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(t.onAccent)
                    .padding(.horizontal, 14).frame(height: 30)
                    .background(Capsule().fill(t.accent))
            }
            .buttonStyle(.plain)
            .disabled(!ctx.reading.isEmpty)
            .opacity(ctx.reading.isEmpty ? 1 : 0.6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "PDF": return "doc.richtext"
        case "Word", "Document": return "doc.text"
        case "Excel": return "tablecells"
        case "Slides": return "rectangle.on.rectangle"
        case "Image": return "photo"
        default: return "doc.plaintext"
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
