import SwiftUI
import AppKit

// ═════════════════════════════════════════════
// Compact layout — small floating control bar with a
// frosted glass answer panel that drops down beneath it.
// "Hide" folds the panel away and leaves only the bar.
// ═════════════════════════════════════════════

private let bubbleBlue = Color(hex: 0x2563EB)

/// Frosted dark/light glass used by the bar and the panel
struct GlassBackground<S: Shape>: View {
    @Environment(\.wk) private var t
    let shape: S
    var transparency: Double
    var solid: Bool

    var body: some View {
        let tint = t.isDark ? Color(hex: 0x16171A) : Color.white
        let g = Glass.levels(transparency, solid: solid)   // see Glass in TeachingOverlayView.swift
        ZStack {
            if g.blur > 0, !solid { VisualEffectBlur(material: t.isDark ? .hudWindow : .popover).opacity(g.blur) }
            tint.opacity(g.tint)
        }
        .clipShape(shape)
        .overlay(shape.stroke(t.isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.10), lineWidth: 1))
    }
}

@available(macOS 14.2, *)
struct CompactOverlay: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        VStack(spacing: 8) {
            ControlBar(vm: vm)
            if !vm.isCollapsed {
                GlassAnswerPanel(vm: vm)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, vm.isCollapsed ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// ── Control bar ──────────────────────────────

@available(macOS 14.2, *)
struct ControlBar: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @ObservedObject private var keys = ShortcutStore.shared
    @State private var confirmEnd = false

    var body: some View {
        HStack(spacing: 6) {
            WhoKnowsLogoView(size: 26)
                .clipShape(Circle())
                .help("Who Knows")

            if vm.isRecording {
                HStack(spacing: 5) {
                    Circle().fill(Color(hex: 0xEF4444)).frame(width: 6, height: 6)
                    Text(vm.formattedDuration)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(t.text2)
                }
                .padding(.horizontal, 6)
            }

            Button { vm.toggleCollapsed() } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.isCollapsed ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(vm.isCollapsed ? "Show" : "Hide").font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(t.text)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(vm.isCollapsed ? "Show answers" : "Hide answers")

            if vm.isRecording {
                // Mute my mic (the meeting keeps being transcribed)
                Button { vm.toggleMute() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: vm.isMuted ? "mic.slash.fill" : "mic.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(vm.isMuted ? "Unmute" : "Mute").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(vm.isMuted ? .white : t.text)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(vm.isMuted ? Color(hex: 0xF59E0B)
                                               : (t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(vm.isMuted ? "Unmute my microphone" : keys.help("Mute my microphone — the meeting is still transcribed", .muteMe))

                // Stop listening completely
                Button { vm.stopSession() } label: {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.white).frame(width: 8, height: 8)
                        Text("Stop").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Color(hex: 0xEF4444)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(keys.help("Stop listening", .toggleListening))
                .accessibilityLabel("Stop listening")
            } else {
                Button { vm.startSession() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "mic.fill").font(.system(size: 10.5, weight: .semibold))
                        Text("Start").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(t.text)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(keys.help("Start listening", .toggleListening))
                .accessibilityLabel("Start listening")
            }
            if !vm.showSessionSetup {
                endSessionButton
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 38)
        .background(GlassBackground(shape: Capsule(), transparency: vm.transparencyPercent, solid: vm.isFocusMode))
        .fixedSize()
        .padding(.top, 5)
    }

    /// "End" → asks once inline → ends the session
    @ViewBuilder private var endSessionButton: some View {
        if confirmEnd {
            HStack(spacing: 4) {
                Text("End session?").font(.system(size: 12, weight: .medium)).foregroundColor(t.text2)
                    .padding(.leading, 4)
                Button { confirmEnd = false; vm.endSession() } label: {
                    Text("End").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(Color(hex: 0xEF4444)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Button { confirmEnd = false } label: {
                    Text("Cancel").font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        } else {
            Button { confirmEnd = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "power").font(.system(size: 10.5, weight: .bold))
                    Text("End").font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(t.text)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(keyHelp("End this session — clears answers and transcript, starts a new one", .endSession))
        }
    }
}

// ── Answer panel ─────────────────────────────

@available(macOS 14.2, *)
struct GlassAnswerPanel: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @ObservedObject private var keys = ShortcutStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader
            if let msg = vm.statusMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundColor(t.warn)
                    Text(msg).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button { vm.statusMessage = nil } label: { Image(systemName: "xmark").foregroundColor(t.text3) }
                        .buttonStyle(.plain)
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if vm.showSessionSetup {
                SessionSetupView(vm: vm)
            } else {
                conversation
                if ScreenBar.isVisible(vm) {
                    ScreenBar(vm: vm).padding(.horizontal, 14).padding(.top, 8)
                }
                QuickActions(vm: vm)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                CompactInput(vm: vm)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
                                    transparency: vm.transparencyPercent, solid: vm.isFocusMode))
        .overlay(ResizeCorners())
    }

    private var panelHeader: some View {
        HStack(spacing: 8) {
            if vm.isRecording {
                LevelMeter(label: "You", level: vm.micLevel, muted: vm.isMuted)
                LevelMeter(label: "Them", level: vm.systemAudioLevel, muted: vm.isOthersMuted)
            } else {
                Text("Not listening").font(.system(size: 11)).foregroundColor(t.text3)
            }
            Spacer(minLength: 4)
            if vm.qaHistory.count > 1 {
                Text("\(vm.selectedIndex + 1)/\(vm.qaHistory.count)")
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(t.text3)
                smallIcon("chevron.left", keys.help("Previous answer", .previousAnswer)) { vm.selectPrevious() }
                    .disabled(vm.selectedIndex == 0)
                smallIcon("chevron.right", keys.help("Next answer", .nextAnswer)) { vm.selectNext() }
                    .disabled(vm.isOnLatest)
            }
            smallIcon(vm.isDarkTheme ? "sun.max" : "moon", "Switch theme") { vm.toggleTheme() }
            smallIcon("arrow.up.left.and.arrow.down.right", "Full layout") { vm.setCompactStyle(false) }
            smallIcon("gearshape", "Settings") { vm.openSettings() }
            smallIcon("xmark", keyHelp("Hide overlay", .toggleOverlay)) { vm.close() }
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 6)
    }

    private func smallIcon(_ name: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(t.text3)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder private var conversation: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let e = vm.selectedEntry {
                // Answer only — the transcript that was sent is not repeated as a message
                ScrollView(.vertical, showsIndicators: false) {
                    CompactAnswer(entry: e)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                AutoAnswerNote(vm: vm).padding(.horizontal, 12)
                // With code on screen, the transcript box only appears once someone speaks
                let hasCode = e.answer?.code.isEmpty == false
                // Hidden entirely when Settings › Appearance › Show live transcript is off
                if vm.showLiveTranscript, hasCode ? !vm.liveRound.isEmpty : (vm.isRecording || !vm.liveRound.isEmpty) {
                    LiveRoundView(vm: vm, maxHeight: hasCode ? 64 : 120)
                        .padding(.horizontal, 10)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(vm.isRecording ? "Listening to the call" : "Ready when your call starts")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(t.text)
                    if !vm.isRecording {
                        Text(keyLabel(.toggleListening).isEmpty ? "Press Start in the bar to start listening." : "Press \(keyLabel(.toggleListening)) or Start in the bar to start listening.")
                            .font(.system(size: 13)).foregroundColor(t.text2)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)
                AutoAnswerNote(vm: vm).padding(.horizontal, 12)
                if vm.showLiveTranscript, vm.isRecording || !vm.liveRound.isEmpty {
                    LiveRoundView(vm: vm, maxHeight: .infinity)
                        .padding(.horizontal, 10)
                } else if !vm.showLiveTranscript, vm.isRecording {
                    // Transcript hidden: say that it is still listening, so the empty panel isn't confusing
                    Text("Transcript is hidden. Still listening — press \(keyLabel(.assist).isEmpty ? "Assist" : keyLabel(.assist)) when you're asked something.")
                        .font(.system(size: 12)).foregroundColor(t.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Full code from a ⌘4 / "Code" answer: every line, monospaced, selectable,
/// scrolls sideways for long lines, one-click copy.
struct CodeBlock: View {
    @Environment(\.wkSurface) private var surface
    @Environment(\.wk) private var t
    let code: String
    let language: String
    var fontSize: CGFloat = 12.5
    @State private var copied = false

    private var displayLanguage: String {
        let names = ["javascript": "JavaScript", "js": "JavaScript", "typescript": "TypeScript", "ts": "TypeScript",
                     "csharp": "C#", "c#": "C#", "cs": "C#", "python": "Python", "sql": "SQL", "java": "Java",
                     "cpp": "C++", "c++": "C++", "go": "Go", "golang": "Go", "html": "HTML", "css": "CSS",
                     "vue": "Vue", "kotlin": "Kotlin", "swift": "Swift", "rust": "Rust", "bash": "Bash", "shell": "Shell"]
        let l = language.lowercased()
        return l.isEmpty ? "Code" : names[l] ?? language.capitalized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 10, weight: .semibold))
                Text(displayLanguage)
                    .font(.system(size: 11, weight: .semibold))
                Text("· \(code.components(separatedBy: "\n").count) lines").font(.system(size: 11))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    ClipboardWatcher.shared.markOwnCopy()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Copy code")
            }
            .foregroundColor(t.text2)
            .padding(.horizontal, 10)
            .frame(height: 28)
            Rectangle().fill(t.border).frame(height: 1)
            // Real code layout: long lines stay on one line and scroll sideways
            // (trackpad, or the "Scroll code left/right" shortcuts, ⌃⌥← →)
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundColor(t.text)
                    .lineSpacing(2)
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.input.opacity(surface)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(t.border, lineWidth: 1))
    }
}

/// The AI answer (say this, key points, likely follow-up)
struct CompactAnswer: View {
    @Environment(\.wk) private var t
    let entry: QAEntry

    var body: some View {
        if entry.isLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Thinking…").font(.system(size: 13)).foregroundColor(t.text2)
            }
        } else if let a = entry.answer {
            VStack(alignment: .leading, spacing: 10) {
                Text("\u{201C}\(a.sayThis)\u{201D}")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(t.text)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !a.code.isEmpty {
                    CodeBlock(code: a.code, language: a.codeLanguage)
                }
                ForEach(Array(a.keyPoints.enumerated()), id: \.offset) { _, p in
                    let parts = splitKeyPoint(p)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(t.text3).frame(width: 4, height: 4).offset(y: -2)
                        (parts.label.map { Text($0 + ". ").fontWeight(.semibold).foregroundColor(t.text) } ?? Text(""))
                            + Text(parts.text).foregroundColor(t.text2)
                    }
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !a.likelyFollowUp.isEmpty {
                    (Text("Likely next: ").foregroundColor(t.text3) + Text(a.likelyFollowUp).foregroundColor(t.text2))
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled)
        }
    }
}

// ── Live transcript: ONE block for everything said since the last Assist ──

@available(macOS 14.2, *)
struct LiveRoundView: View {
    @ObservedObject var vm: OverlayViewModel
    var maxHeight: CGFloat = 140
    @Environment(\.wk) private var t

    var body: some View {
        let pieces = vm.liveRound
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(vm.isRecording ? t.live : t.text3.opacity(0.6)).frame(width: 6, height: 6)
                SectionLabel(text: "Live transcript")
                Spacer(minLength: 4)
                if !pieces.isEmpty {
                    Text(keyLabel(.assist).isEmpty ? "Assist sends this to AI" : "\(keyLabel(.assist)) sends this to AI").font(.system(size: 10.5)).foregroundColor(t.text3)
                }
            }
            if pieces.isEmpty {
                Text("Everything said in the call collects here until you press Assist.")
                    .font(.system(size: 12.5)).foregroundColor(t.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            combined(pieces)
                                .font(.system(size: 13.5))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                            Color.clear.frame(height: 1).id("end")
                        }
                    }
                    .frame(maxHeight: maxHeight)
                    .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: pieces.reduce(0) { $0 + $1.text.count }) { _, _ in
                        proxy.scrollTo("end", anchor: .bottom)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(t.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08), lineWidth: 1))
    }

    /// One flowing paragraph; a small inline label only where the speaker changes
    private func combined(_ pieces: [OverlayViewModel.LivePiece]) -> Text {
        var out = Text("")
        var previous: String? = nil
        for p in pieces {
            let isMe = p.speaker == "Me"
            if p.speaker != previous {
                out = out + Text((previous == nil ? "" : "  ") + (isMe ? "You: " : "Them: "))
                    .fontWeight(.semibold)
                    .foregroundColor(isMe ? t.text3 : t.accent)
                previous = p.speaker
            }
            out = out + Text(p.text + " ").foregroundColor(isMe ? t.text2 : t.text)
        }
        return out
    }
}

// ── Quick actions (inline, like text links) ──

@available(macOS 14.2, *)
struct QuickActions: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @ObservedObject private var keys = ShortcutStore.shared

    var body: some View {
        let busy = vm.selectedEntry?.isLoading ?? false
        let hasAnswer = vm.selectedEntry?.answer != nil
        ViewThatFits(in: .horizontal) {
            row(full: true, busy: busy, hasAnswer: hasAnswer)
            row(full: false, busy: busy, hasAnswer: hasAnswer)
        }
    }

    private func row(full: Bool, busy: Bool, hasAnswer: Bool) -> some View {
        HStack(spacing: 6) {
            action("sparkles", "Assist", help: keys.help("What should I say?", .assist)) { vm.requestWhatShouldISay() }
            dot
            action("macwindow", keys.label(.readScreen).isEmpty ? "Screen" : "Screen \(keys.label(.readScreen))", help: keys.help("Read my screen and answer about it", .readScreen)) { vm.askAboutScreen() }
                .disabled(busy)
            dot
            action("doc.on.clipboard", keys.label(.askClipboard).isEmpty ? "Copied" : "Copied \(keys.label(.askClipboard))", help: keys.help("Answer about what I copied this session", .askClipboard)) { vm.askAboutClipboard() }
                .disabled(busy)
            dot
            action("text.bubble", "Follow-up", help: keys.help("Prep the likely follow-up", .followUp)) { vm.prepFollowUp() }
                .disabled(!hasAnswer || busy)
            dot
            action("arrow.down.right.and.arrow.up.left", "Shorter", help: keys.help("Shorter", .shorter)) { vm.refine("shorter") }
                .disabled(!hasAnswer || busy)
            if full {
                dot
                action("lightbulb", "Example", help: keys.help("With an example", .example)) { vm.refine("example") }
                    .disabled(!hasAnswer || busy)
                dot
                action("chevron.left.forwardslash.chevron.right", "Code", help: keys.help("Show code", .code)) { vm.refine("code") }
                    .disabled(!hasAnswer || busy)
            }
            dot
            action("arrow.triangle.2.circlepath", "Recap", help: keys.help("Recap the call so far", .recap)) { vm.recap() }
            Spacer(minLength: 0)
        }
    }

    private var dot: some View {
        Circle().fill(t.text3.opacity(0.6)).frame(width: 3, height: 3)
    }

    private func action(_ icon: String, _ label: String, help: String, run: @escaping () -> Void) -> some View {
        ActionLink(icon: icon, label: label, run: run).help(help)
    }
}

struct ActionLink: View {
    @Environment(\.wk) private var t
    @Environment(\.isEnabled) private var enabled
    let icon: String
    let label: String
    let run: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .medium))
                Text(label).font(.system(size: 12.5, weight: .medium))
            }
            .foregroundColor(hover ? t.text : t.text2)
            .padding(.horizontal, 4)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .onHover { hover = $0 }
        .fixedSize()
    }
}

// ── Input ────────────────────────────────────

@available(macOS 14.2, *)
struct CompactInput: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @FocusState private var focused: Bool
    private let subjects = ["General", "Coding", "System design", "Behavioral"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Ask about the conversation, or", text: $vm.userInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundColor(t.text)
                    .focused($focused)
                    .onSubmit { vm.submitCustomQuery() }
                    .accessibilityLabel("Ask Who Knows")
                if vm.userInputText.isEmpty, !keyLabel(.assist).isEmpty {
                    keycap(keyLabel(.assist))
                    Text("for Assist").font(.system(size: 12)).foregroundColor(t.text3).fixedSize()
                }
            }
            HStack(spacing: 6) {
                Menu {
                    ForEach(subjects, id: \.self) { s in
                        Button(s) { vm.subject = s }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkle").font(.system(size: 10))
                        Text(vm.subject).font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(t.text2)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .overlay(Capsule().stroke(t.isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Interview type")

                Menu {
                    Button("Copy answer") { vm.copySelectedAnswer() }.disabled(vm.selectedEntry?.answer == nil)
                    Button("Regenerate") { vm.regenerate() }.disabled(vm.selectedEntry == nil)
                    Button("Export notes") { vm.exportTranscript() }
                    Divider()
                    Button("Settings…") { vm.openSettings() }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).foregroundColor(t.text3)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")

                Spacer()

                Button { vm.submitCustomQuery() } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(bubbleBlue))
                }
                .buttonStyle(.plain)
                .help(vm.userInputText.isEmpty ? keyHelp("What should I say?", .assist) : "Send")
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(t.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(focused ? bubbleBlue.opacity(0.7) : (t.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)), lineWidth: 1))
        .onChange(of: vm.isFocusMode) { _, on in if on { focused = true } }
    }

    private func keycap(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(t.text2)
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background(RoundedRectangle(cornerRadius: 4).stroke(t.isDark ? Color.white.opacity(0.2) : Color.black.opacity(0.15), lineWidth: 1))
    }
}
