import SwiftUI
import AppKit

// ═════════════════════════════════════════════
// Design tokens (match Resources/ux_designs)
// ═════════════════════════════════════════════

struct WKTheme {
    let panel, card, border, divider, text, text2, text3, chip, btn, btnBorder, input, num, sel, accent, onAccent, live, warn: Color
    let isDark: Bool

    static let dark = WKTheme(
        panel: Color(hex: 0x131417), card: Color(hex: 0x1A1C20), border: Color(hex: 0x26282D),
        divider: Color(hex: 0x222428), text: Color(hex: 0xF2F3F5), text2: Color(hex: 0xC9CDD4),
        text3: Color(hex: 0x8B919C), chip: Color(hex: 0x1C1E22), btn: Color(hex: 0x16181B),
        btnBorder: Color(hex: 0x2A2D33), input: Color(hex: 0x0F1012), num: Color(hex: 0x2A2D33),
        sel: Color(hex: 0x1C2230), accent: Color(hex: 0x8AB4FF), onAccent: Color(hex: 0x0A0B0D),
        live: Color(hex: 0x22C55E), warn: Color(hex: 0xF5B971), isDark: true
    )
    static let light = WKTheme(
        panel: Color(hex: 0xFFFFFF), card: Color(hex: 0xF6F7F9), border: Color(hex: 0xE1E3E8),
        divider: Color(hex: 0xECEDF0), text: Color(hex: 0x111214), text2: Color(hex: 0x3D424A),
        text3: Color(hex: 0x5F6670), chip: Color(hex: 0xF1F2F4), btn: Color(hex: 0xFFFFFF),
        btnBorder: Color(hex: 0xD9DCE1), input: Color(hex: 0xF6F7F9), num: Color(hex: 0xE4E6EA),
        sel: Color(hex: 0xEAF0FC), accent: Color(hex: 0x1F5FD6), onAccent: Color(hex: 0xFFFFFF),
        live: Color(hex: 0x16A34A), warn: Color(hex: 0x9A5A0B), isDark: false
    )
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

private struct WKThemeKey: EnvironmentKey { static let defaultValue = WKTheme.dark }
extension EnvironmentValues {
    var wk: WKTheme {
        get { self[WKThemeKey.self] }
        set { self[WKThemeKey.self] = newValue }
    }
}

// ═════════════════════════════════════════════
// Small building blocks
// ═════════════════════════════════════════════

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct PanelBackground: View {
    @Environment(\.wk) private var t
    var transparency: Double
    var solid: Bool
    var cornerRadius: CGFloat

    var body: some View {
        let opacity = solid ? 1.0 : max(0.05, 1.0 - transparency / 100.0)
        ZStack {
            if !solid {
                VisualEffectBlur(material: t.isDark ? .hudWindow : .popover)
            }
            t.panel.opacity(opacity)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

public struct WhoKnowsLogoView: View {
    public var size: CGFloat = 20
    public init(size: CGFloat = 20) { self.size = size }

    public var body: some View {
        Group {
            if let image = Self.logo {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.black
                    Text("W?K").font(.system(size: size * 0.36, weight: .black)).foregroundColor(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        .accessibilityLabel("Who Knows")
    }

    private static let logo: NSImage? = {
        let candidates = [
            Bundle.main.bundlePath + "/Contents/Resources/AppLogo.png",
            "/Applications/Who Knows.app/Contents/Resources/AppLogo.png"
        ]
        for p in candidates { if let img = NSImage(contentsOfFile: p) { return img } }
        return nil
    }()
}

struct SectionLabel: View {
    @Environment(\.wk) private var t
    let text: String
    var color: Color? = nil
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundColor(color ?? t.text3)
    }
}

struct KeyHint: View {
    @Environment(\.wk) private var t
    let text: String
    var body: some View {
        Text(text).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundColor(t.text3)
    }
}

struct IconButton: View {
    @Environment(\.wk) private var t
    let systemName: String
    let help: String
    var active: Bool = false
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(tint ?? (active ? t.accent : t.text2))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? t.sel : (hover ? t.chip : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.wk) private var t
    var height: CGFloat = 32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(t.text)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(configuration.isPressed ? t.chip : t.btn))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(t.btnBorder, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.wk) private var t
    var height: CGFloat = 44
    var useAccent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(useAccent ? t.onAccent : (t.isDark ? Color(hex: 0x0A0B0D) : .white))
            .padding(.horizontal, 18)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(useAccent ? t.accent : t.text)
                .opacity(configuration.isPressed ? 0.85 : 1))
            .contentShape(Rectangle())
    }
}

struct Segmented: View {
    @Environment(\.wk) private var t
    let options: [String]
    @Binding var selection: String
    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { opt in
                let on = opt == selection
                Button { selection = opt } label: {
                    Text(opt)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundColor(on ? t.text : t.text2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(on ? (t.isDark ? Color(hex: 0x2E3137) : .white) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.chip))
    }
}

struct LevelMeter: View {
    @Environment(\.wk) private var t
    let label: String
    let level: Float
    let muted: Bool
    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundColor(muted ? t.text3.opacity(0.6) : t.text3)
            ZStack(alignment: .leading) {
                Capsule().fill(t.num).frame(width: 18, height: 4)
                Capsule()
                    .fill(muted ? Color.clear : (level > 0.04 ? t.live : t.text3.opacity(0.5)))
                    .frame(width: max(3, CGFloat(min(level, 1)) * 18), height: 4)
            }
        }
        .help(muted ? "\(label): not transcribing" : "\(label): audio level")
    }
}

/// Splits "API. POST /shorten …" into ("API", "POST /shorten …")
func splitKeyPoint(_ s: String) -> (label: String?, text: String) {
    if let r = s.range(of: ". "), s.distance(from: s.startIndex, to: r.lowerBound) <= 18 {
        let label = String(s[..<r.lowerBound])
        if label.split(separator: " ").count <= 3 { return (label, String(s[r.upperBound...])) }
    }
    return (nil, s)
}

// ═════════════════════════════════════════════
// Root
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
public struct TeachingOverlayView: View {
    @ObservedObject public var viewModel: OverlayViewModel
    public init(viewModel: OverlayViewModel) { self.viewModel = viewModel }

    public var body: some View {
        let theme = viewModel.isDarkTheme ? WKTheme.dark : WKTheme.light
        Group {
            if viewModel.isCompactStyle {
                CompactOverlay(vm: viewModel)
            } else if viewModel.isCollapsed {
                CollapsedPill(vm: viewModel)
            } else {
                MainPanel(vm: viewModel)
            }
        }
        .environment(\.wk, theme)
        .preferredColorScheme(viewModel.isDarkTheme ? .dark : .light)
    }
}

// ═════════════════════════════════════════════
// Main panel (responsive)
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
struct MainPanel: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 720
            let xwide = geo.size.width >= 960
            VStack(spacing: 0) {
                HeaderBar(vm: vm, wide: wide)
                Rectangle().fill(t.divider).frame(height: 1)
                if let msg = vm.statusMessage {
                    StatusBanner(message: msg) { vm.statusMessage = nil }
                }
                if vm.showSettings {
                    SettingsScreen(vm: vm, wide: wide)
                } else if vm.showHistory && !wide {
                    HistoryScreen(vm: vm)
                } else {
                    HStack(spacing: 0) {
                        if wide {
                            HistorySidebar(vm: vm).frame(width: 280)
                            Rectangle().fill(t.divider).frame(width: 1)
                        }
                        ContentColumn(vm: vm, xwide: xwide)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(PanelBackground(transparency: vm.transparencyPercent, solid: vm.isFocusMode, cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(vm.isFocusMode ? t.accent.opacity(0.6) : t.border, lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "line.diagonal")
                .font(.system(size: 9, weight: .semibold))
                .rotationEffect(.degrees(90))
                .foregroundColor(t.text3.opacity(0.6))
                .padding(6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

@available(macOS 14.2, *)
struct HeaderBar: View {
    @ObservedObject var vm: OverlayViewModel
    let wide: Bool
    @Environment(\.wk) private var t

    var body: some View {
        HStack(spacing: 6) {
            WhoKnowsLogoView(size: 22)
            if wide {
                Text("Who Knows").font(.system(size: 13.5, weight: .semibold)).foregroundColor(t.text)
                    .padding(.trailing, 2)
            }
            statusChip
            Spacer(minLength: 4)
            IconButton(systemName: vm.isRecording ? "stop.fill" : "mic.fill",
                       help: vm.isRecording ? "Stop listening (⌘↵)" : "Start listening (⌘↵)",
                       tint: vm.isRecording ? Color(hex: 0xEF4444) : nil) { vm.toggleRecording() }
            IconButton(systemName: vm.isDarkTheme ? "sun.max" : "moon",
                       help: vm.isDarkTheme ? "Switch to light mode" : "Switch to dark mode") { vm.toggleTheme() }
            if !wide {
                IconButton(systemName: "clock.arrow.circlepath", help: "Session history",
                           active: vm.showHistory) {
                    vm.showSettings = false
                    vm.showHistory.toggle()
                }
            }
            IconButton(systemName: "slider.horizontal.3", help: "Settings", active: vm.showSettings) {
                vm.showHistory = false
                vm.showSettings.toggle()
            }
            IconButton(systemName: "arrow.down.right.and.arrow.up.left", help: "Compact layout") { vm.setCompactStyle(true) }
            IconButton(systemName: "minus", help: "Collapse to pill") { vm.toggleCollapsed() }
            IconButton(systemName: "xmark", help: "Hide overlay (⌘\\)") { vm.close() }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
    }

    private var statusChip: some View {
        HStack(spacing: 7) {
            Circle().fill(vm.isRecording ? t.live : t.text3.opacity(0.7)).frame(width: 7, height: 7)
            Text(vm.isRecording ? "Listening" : "Ready")
                .font(.system(size: 12, weight: .medium)).foregroundColor(t.text2)
            if vm.isRecording {
                Text(vm.formattedDuration)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced)).foregroundColor(t.text3)
                LevelMeter(label: "You", level: vm.micLevel, muted: vm.isMuted)
                LevelMeter(label: "Them", level: vm.systemAudioLevel, muted: vm.isOthersMuted)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(t.chip))
        .lineLimit(1)
        .fixedSize()
    }
}

struct StatusBanner: View {
    @Environment(\.wk) private var t
    let message: String
    let dismiss: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundColor(t.warn)
            Text(message).font(.system(size: 12)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundColor(t.text3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(t.warn.opacity(0.10))
    }
}

// ═════════════════════════════════════════════
// Content column: question → answer → actions → transcript → input
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
struct ContentColumn: View {
    @ObservedObject var vm: OverlayViewModel
    let xwide: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let entry = vm.selectedEntry {
                QuestionHeader(vm: vm, entry: entry, xwide: xwide)
                AnswerCard(vm: vm, entry: entry, xwide: xwide)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                ActionRow(vm: vm, disabled: entry.isLoading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            } else {
                EmptyStateView(vm: vm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            TranscriptStrip(vm: vm)
            InputBar(vm: vm)
        }
    }
}

@available(macOS 14.2, *)
struct EmptyStateView: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    private let subjects = ["General", "Coding", "System design", "Behavioral"]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if vm.isRecording {
                    Image(systemName: "waveform").font(.system(size: 22, weight: .medium)).foregroundColor(t.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Listening to the call").font(.system(size: 19, weight: .semibold)).foregroundColor(t.text)
                        Text("When you're asked something, press ⌘K or type the question below.")
                            .font(.system(size: 13.5)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
                    }
                    Button { vm.requestWhatShouldISay() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("What should I say?")
                            Text("⌘K").font(.system(size: 11, design: .monospaced)).opacity(0.7)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(useAccent: true))
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ready when your call starts").font(.system(size: 19, weight: .semibold)).foregroundColor(t.text)
                        Text("I'll transcribe both sides of the call and suggest what to say.")
                            .font(.system(size: 13.5)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Subject")
                        FlowChips(options: subjects, selection: $vm.subject)
                    }
                    Button { vm.startSession() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "mic.fill")
                            Text("Start listening")
                            Text("⌘↵").font(.system(size: 11, design: .monospaced)).opacity(0.6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 46))
                }

                if !vm.hasAPIKey {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "key").font(.system(size: 12)).foregroundColor(t.warn)
                        Text("No Gemini key yet, so answers come from the small offline library. Add a key in Settings.")
                            .font(.system(size: 12)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(t.warn.opacity(0.10)))
                }
            }
            .padding(20)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FlowChips: View {
    @Environment(\.wk) private var t
    let options: [String]
    @Binding var selection: String
    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.self) { opt in
                let on = opt == selection
                Button { selection = opt } label: {
                    Text(opt)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundColor(on ? t.text : t.text2)
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(Capsule().fill(on ? t.sel : t.btn))
                        .overlay(Capsule().stroke(on ? t.accent : t.btnBorder, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

@available(macOS 14.2, *)
struct QuestionHeader: View {
    @ObservedObject var vm: OverlayViewModel
    let entry: QAEntry
    let xwide: Bool
    @Environment(\.wk) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SectionLabel(text: "Question \(vm.selectedIndex + 1) of \(vm.qaHistory.count) · \(entry.sessionTime)")
                Spacer(minLength: 4)
                if !vm.isOnLatest {
                    Button("Jump to latest") { vm.selectLatest() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(t.accent)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(t.chip))
                }
                navButton("chevron.left", "Previous question (⌘[)", enabled: vm.selectedIndex > 0) { vm.selectPrevious() }
                    .keyboardShortcut("[", modifiers: .command)
                navButton("chevron.right", "Next question (⌘])", enabled: !vm.isOnLatest) { vm.selectNext() }
                    .keyboardShortcut("]", modifiers: .command)
            }
            Text(entry.question)
                .font(.system(size: xwide ? 19 : 16, weight: .semibold))
                .foregroundColor(t.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if vm.qaHistory.count > 1 && vm.qaHistory.count <= 24 {
                HStack(spacing: 4) {
                    ForEach(Array(vm.qaHistory.enumerated()), id: \.element.id) { i, item in
                        Button { vm.select(item.id) } label: {
                            Capsule()
                                .fill(i == vm.selectedIndex ? t.accent : t.num)
                                .frame(width: i == vm.selectedIndex ? 22 : 10, height: 4)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Go to question \(i + 1)")
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    private func navButton(_ icon: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(t.text)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(t.btn))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(t.btnBorder, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .help(help)
        .accessibilityLabel(help)
    }
}

@available(macOS 14.2, *)
struct AnswerCard: View {
    @ObservedObject var vm: OverlayViewModel
    let entry: QAEntry
    let xwide: Bool
    @Environment(\.wk) private var t

    private var refinementLabel: String? {
        switch entry.refinement {
        case "shorter": return "Shorter"
        case "example": return "With example"
        case "deeper": return "Deeper"
        case "code": return "With code"
        default: return nil
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    SectionLabel(text: "Say this", color: t.accent)
                    if let r = refinementLabel {
                        Text(r).font(.system(size: 10.5, weight: .medium)).foregroundColor(t.text2)
                            .padding(.horizontal, 7).frame(height: 18)
                            .background(Capsule().fill(t.chip))
                    }
                    Spacer()
                    IconButton(systemName: "doc.on.doc", help: "Copy answer") { vm.copySelectedAnswer() }
                        .disabled(entry.answer == nil)
                    IconButton(systemName: "arrow.clockwise", help: "Regenerate answer") { vm.regenerate() }
                        .disabled(entry.isLoading)
                }

                if entry.isLoading {
                    SkeletonAnswer(columns: xwide ? 3 : 1)
                } else if let a = entry.answer {
                    Text(a.sayThis)
                        .font(.system(size: xwide ? 20 : 16.5, weight: .medium))
                        .foregroundColor(t.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .frame(maxWidth: 760, alignment: .leading)

                    if !a.keyPoints.isEmpty {
                        Rectangle().fill(t.border).frame(height: 1)
                        SectionLabel(text: "Key points")
                        KeyPointsView(points: a.keyPoints, columns: xwide ? 3 : 1)
                    }

                    if !a.likelyFollowUp.isEmpty {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Likely follow-up").font(.system(size: 11)).foregroundColor(t.text3)
                                Text(a.likelyFollowUp).font(.system(size: 13, weight: .medium)).foregroundColor(t.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Button("Prep answer") { vm.prepFollowUp() }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.panel))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(t.btnBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                }
            }
            .padding(16)
        }
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(t.border, lineWidth: 1))
    }
}

struct KeyPointsView: View {
    @Environment(\.wk) private var t
    let points: [String]
    let columns: Int

    var body: some View {
        let grid = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: columns)
        LazyVGrid(columns: grid, alignment: .leading, spacing: 10) {
            ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                let parts = splitKeyPoint(p)
                HStack(alignment: .top, spacing: 12) {
                    Text("\(i + 1)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(t.text)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(t.num))
                    (parts.label.map { Text($0 + ". ").fontWeight(.semibold).foregroundColor(t.text) } ?? Text(""))
                        + Text(parts.text).foregroundColor(t.text2)
                }
                .font(.system(size: 13.5))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            }
        }
    }
}

struct SkeletonAnswer: View {
    @Environment(\.wk) private var t
    let columns: Int
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Writing answer").font(.system(size: 12.5)).foregroundColor(t.text2)
            }
            bar(0.92, 16)
            bar(0.7, 16)
            Rectangle().fill(t.border).frame(height: 1).padding(.vertical, 4)
            let grid = Array(repeating: GridItem(.flexible(), spacing: 16), count: columns)
            LazyVGrid(columns: grid, alignment: .leading, spacing: 10) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 12) {
                        Circle().fill(t.num).frame(width: 22, height: 22)
                        bar(0.8, 12)
                    }
                }
            }
        }
        .opacity(pulse ? 1 : 0.5)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    private func bar(_ fraction: CGFloat, _ height: CGFloat) -> some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: 4).fill(t.num).frame(width: g.size.width * fraction)
        }
        .frame(height: height)
    }
}

@available(macOS 14.2, *)
struct ActionRow: View {
    @ObservedObject var vm: OverlayViewModel
    let disabled: Bool
    @Environment(\.wk) private var t

    private let actions: [(String, String, KeyEquivalent)] = [
        ("Shorter", "shorter", "1"), ("Example", "example", "2"),
        ("Go deeper", "deeper", "3"), ("Show code", "code", "4")
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(actions, id: \.1) { label, key, shortcut in
                Button { vm.refine(key) } label: {
                    VStack(spacing: 1) {
                        Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                        KeyHint(text: "⌘\(shortcut.character)")
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.btn))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(t.btnBorder, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(shortcut, modifiers: .command)
                .disabled(disabled)
                .opacity(disabled ? 0.5 : 1)
            }
        }
    }
}

@available(macOS 14.2, *)
struct TranscriptStrip: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        if vm.isRecording || !vm.dialogueList.isEmpty {
            VStack(spacing: 0) {
                Rectangle().fill(t.divider).frame(height: 1)
                Button { withAnimation(.easeInOut(duration: 0.2)) { vm.showTranscript.toggle() } } label: {
                    HStack(spacing: 8) {
                        if let line = vm.lastLine {
                            speakerTag(line.speaker)
                            Text(line.text).font(.system(size: 12)).foregroundColor(t.text2).lineLimit(1)
                        } else {
                            Text("Waiting for speech…").font(.system(size: 12)).foregroundColor(t.text3)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: vm.showTranscript ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10, weight: .semibold)).foregroundColor(t.text3)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show live transcript")

                if vm.showTranscript {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(vm.dialogueList) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        speakerTag(item.speaker)
                                        Text(item.text).font(.system(size: 12.5))
                                            .foregroundColor(item.isPartial ? t.text3 : t.text)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                    .id(item.id)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 150)
                        .onAppear { if let last = vm.dialogueList.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                        .onChange(of: vm.dialogueList.count) { _, _ in
                            if let last = vm.dialogueList.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                        }
                    }
                }
            }
        }
    }

    private func speakerTag(_ speaker: String) -> some View {
        let isMe = speaker == "Me"
        return Text(isMe ? "You" : "Them")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(isMe ? t.text2 : t.accent)
            .frame(width: 38, alignment: .leading)
    }
}

@available(macOS 14.2, *)
struct InputBar: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(t.divider).frame(height: 1)
            HStack(spacing: 8) {
                TextField("Ask anything, or press ⌘K", text: $vm.userInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundColor(t.text)
                    .focused($focused)
                    .onSubmit { vm.submitCustomQuery() }
                    .accessibilityLabel("Ask Who Knows")
                Button { vm.submitCustomQuery() } label: {
                    Image(systemName: vm.userInputText.isEmpty ? "sparkles" : "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(t.onAccent)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.accent))
                }
                .buttonStyle(.plain)
                .help(vm.userInputText.isEmpty ? "What should I say? (⌘K)" : "Send")
                .accessibilityLabel(vm.userInputText.isEmpty ? "What should I say" : "Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.input))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(focused ? t.accent.opacity(0.7) : t.border, lineWidth: 1))
            .padding(12)
        }
        .onChange(of: vm.isFocusMode) { _, on in if on { focused = true } }
    }
}

// ═════════════════════════════════════════════
// History (sidebar when wide, full screen when narrow)
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
struct HistoryRows: View {
    @ObservedObject var vm: OverlayViewModel
    var showPreview: Bool
    @Environment(\.wk) private var t

    var body: some View {
        if vm.qaHistory.isEmpty {
            Text("Questions you ask will appear here.")
                .font(.system(size: 12.5)).foregroundColor(t.text3)
                .padding(16)
        } else {
            ForEach(Array(vm.qaHistory.enumerated().reversed()), id: \.element.id) { i, item in
                let selected = i == vm.selectedIndex
                Button { vm.select(item.id) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Text(item.sessionTime)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(i == vm.qaHistory.count - 1 ? t.accent : t.text3)
                            .frame(width: 40, alignment: .leading)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.question)
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundColor(t.text)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            if showPreview {
                                Text(item.isLoading ? "Writing answer…" : (item.answer?.sayThis ?? ""))
                                    .font(.system(size: 12)).foregroundColor(t.text2).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? t.sel : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

@available(macOS 14.2, *)
struct HistorySidebar: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "This session · \(vm.qaHistory.count) questions")
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) { HistoryRows(vm: vm, showPreview: false) }
                    .padding(.horizontal, 8)
            }
            Spacer(minLength: 0)
            Button { vm.exportTranscript() } label: {
                Label("Export notes", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(height: 34))
            .padding(12)
        }
    }
}

@available(macOS 14.2, *)
struct HistoryScreen: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IconButton(systemName: "chevron.left", help: "Back") { vm.showHistory = false }
                Text("This session").font(.system(size: 14, weight: .semibold)).foregroundColor(t.text)
                Text("· \(vm.qaHistory.count) questions").font(.system(size: 12)).foregroundColor(t.text3)
                Spacer()
                Button("Export notes") { vm.exportTranscript() }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) { HistoryRows(vm: vm, showPreview: true) }
                    .padding(8)
            }
            Rectangle().fill(t.divider).frame(height: 1)
            HStack(spacing: 14) {
                KeyHint(text: "⌘[ previous")
                KeyHint(text: "⌘] next")
                KeyHint(text: "⌘K ask")
                Spacer()
            }
            .padding(.horizontal, 16).frame(height: 36)
        }
    }
}

// ═════════════════════════════════════════════
// Settings
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
struct SettingsScreen: View {
    @ObservedObject var vm: OverlayViewModel
    let wide: Bool
    @Environment(\.wk) private var t

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IconButton(systemName: "chevron.left", help: "Back") { vm.showSettings = false }
                Text("Settings").font(.system(size: 14, weight: .semibold)).foregroundColor(t.text)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            ScrollView(.vertical, showsIndicators: false) {
                let grid = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: wide ? 2 : 1)
                LazyVGrid(columns: grid, alignment: .leading, spacing: 14) {
                    aiKey
                    appearance
                    answers
                    audio
                    privacy
                    shortcuts
                }
                .padding(16)
            }
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundColor(t.text)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(t.border, lineWidth: 1))
    }

    private func row<Trailing: View>(_ label: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12.5)).foregroundColor(t.text2)
            Spacer(minLength: 8)
            trailing()
        }
    }

    private var appearance: some View {
        card("Appearance") {
            Segmented(options: ["Compact", "Full"], selection: Binding(
                get: { vm.isCompactStyle ? "Compact" : "Full" },
                set: { vm.setCompactStyle($0 == "Compact") }
            ))
            Segmented(options: ["Dark", "Light"], selection: Binding(
                get: { vm.isDarkTheme ? "Dark" : "Light" },
                set: { vm.isDarkTheme = ($0 == "Dark") }
            ))
            VStack(alignment: .leading, spacing: 6) {
                row("Background transparency") {
                    Text("\(Int(vm.transparencyPercent))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(t.text)
                }
                Slider(value: $vm.transparencyPercent, in: 0...95, step: 1).tint(t.accent)
            }
            row("Focus mode (solid, ⌥F)") {
                Toggle("", isOn: Binding(get: { vm.isFocusMode }, set: { _ in vm.toggleFocusMode() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
        }
    }

    private var answers: some View {
        card("Answers") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Length").font(.system(size: 12.5)).foregroundColor(t.text2)
                Segmented(options: ["Short", "Medium", "Detailed"], selection: $vm.answerLength)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Subject").font(.system(size: 12.5)).foregroundColor(t.text2)
                Segmented(options: ["General", "Coding", "System design", "Behavioral"], selection: $vm.subject)
            }
            row("Answer automatically when asked a question") {
                Toggle("", isOn: $vm.autoAnswer).toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
        }
    }

    @State private var revealKey = false

    private var aiKey: some View {
        card("Gemini API key") {
            HStack(spacing: 6) {
                Circle().fill(vm.hasAPIKey ? t.live : t.warn).frame(width: 7, height: 7)
                Text(vm.hasAPIKey ? "Connected" + (vm.aiModelName.map { " — answers from \($0)" } ?? "") : "Not set — using offline answers")
                    .font(.system(size: 12)).foregroundColor(t.text2)
            }
            HStack(spacing: 6) {
                Group {
                    if revealKey {
                        TextField("Paste your key", text: $vm.apiKeyDraft)
                    } else {
                        SecureField("Paste your key", text: $vm.apiKeyDraft)
                    }
                }
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit { vm.saveAPIKey() }
                .accessibilityLabel("Gemini API key")
                Button { revealKey.toggle() } label: {
                    Image(systemName: revealKey ? "eye.slash" : "eye").font(.system(size: 11)).foregroundColor(t.text3)
                }
                .buttonStyle(.plain)
                .help(revealKey ? "Hide key" : "Show key")
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(t.input))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(t.border, lineWidth: 1))
            HStack(spacing: 8) {
                Button { vm.pasteAPIKey() } label: { Label("Paste from clipboard", systemImage: "doc.on.clipboard") }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Save") { vm.saveAPIKey() }.buttonStyle(SecondaryButtonStyle())
                if vm.apiKeyChecking {
                    ProgressView().controlSize(.small)
                } else if let status = vm.apiKeyStatus {
                    Text(status).font(.system(size: 11.5))
                        .foregroundColor(status == "Saved and verified" ? t.live : t.warn)
                        .lineLimit(2)
                }
            }
            Text("Get a free key at aistudio.google.com/apikey")
                .font(.system(size: 11)).foregroundColor(t.text3)
        }
    }

    private var audio: some View {
        card("Audio") {
            row("Transcribe me (⌘M)") {
                LevelMeter(label: "You", level: vm.micLevel, muted: vm.isMuted)
                Toggle("", isOn: Binding(get: { !vm.isMuted }, set: { _ in vm.toggleMute() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
            row("Transcribe them (⌘⇧M)") {
                LevelMeter(label: "Them", level: vm.systemAudioLevel, muted: vm.isOthersMuted)
                Toggle("", isOn: Binding(get: { !vm.isOthersMuted }, set: { _ in vm.toggleOthersMute() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
            Text("If \"Them\" stays flat while people talk, allow Who Knows under Screen & System Audio Recording.")
                .font(.system(size: 11.5)).foregroundColor(t.text3).fixedSize(horizontal: false, vertical: true)
            Button("Open privacy settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var privacy: some View {
        card("Screen sharing") {
            row("Hide this window from screen sharing (⌘⇧G)") {
                Toggle("", isOn: Binding(get: { vm.isGhostMode }, set: { _ in vm.toggleGhostMode() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
        }
    }

    private var shortcuts: some View {
        card("Shortcuts") {
            ForEach([
                ("Start / stop listening", "⌘↵"), ("What should I say?", "⌘K"),
                ("Previous / next question", "⌘[  ⌘]"), ("Shorter · Example · Deeper · Code", "⌘1–4"),
                ("Show / hide overlay", "⌘\\"), ("Focus mode", "⌥F")
            ], id: \.0) { label, keys in
                row(label) {
                    Text(keys)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(t.text)
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(t.chip))
                }
            }
        }
    }
}

// ═════════════════════════════════════════════
// Collapsed pill
// ═════════════════════════════════════════════

@available(macOS 14.2, *)
struct CollapsedPill: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    private var latest: QAEntry? { vm.qaHistory.last }

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(vm.isRecording ? t.live : t.text3.opacity(0.7)).frame(width: 7, height: 7)
            if vm.isRecording {
                Text(vm.formattedDuration)
                    .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(t.text3)
            }
            pillText
                .font(.system(size: 13))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { vm.toggleCollapsed() } label: {
                HStack(spacing: 6) {
                    Text("Open").font(.system(size: 12.5, weight: .semibold))
                    Text("⌘\\").font(.system(size: 10.5, design: .monospaced)).opacity(0.7)
                }
                .foregroundColor(t.onAccent)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Capsule().fill(t.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PanelBackground(transparency: vm.transparencyPercent, solid: vm.isFocusMode, cornerRadius: 26))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(t.border, lineWidth: 1))
    }

    @ViewBuilder private var pillText: some View {
        if let e = latest, e.isLoading {
            Text("Writing answer…").foregroundColor(t.text2)
        } else if let a = latest?.answer {
            Text("Say this: ").fontWeight(.semibold).foregroundColor(t.accent) + Text(a.sayThis).foregroundColor(t.text)
        } else {
            Text(vm.isRecording ? "Listening for questions" : "Ready").foregroundColor(t.text2)
        }
    }
}
