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
/// How opaque inner surfaces (code blocks, inputs) should be, 0…1, following the transparency slider
private struct WKSurfaceKey: EnvironmentKey { static let defaultValue: Double = 1 }
extension EnvironmentValues {
    var wk: WKTheme {
        get { self[WKThemeKey.self] }
        set { self[WKThemeKey.self] = newValue }
    }
    var wkSurface: Double {
        get { self[WKSurfaceKey.self] }
        set { self[WKSurfaceKey.self] = newValue }
    }
}

/// ISSUE: even at the highest transparency the window background stayed mostly solid, so the screen
///        behind (e.g. your code) could not be read through it.
/// CAUSE: the frosted blur was always on (a blur hides what's behind no matter how clear the tint is),
///        the tint never went below 35% (compact) / was mixed with a 62% base, and the slider stopped at 95.
/// FIX:   one mapping for every panel. 0% = solid; the blur fades out by 60%; the tint goes down to 8%
///        at 100%, so at the top of the slider you can clearly see and read the screen behind.
///        Inner surfaces (code block, input) fade with it via the wkSurface environment value.
enum Glass {
    static func levels(_ transparency: Double, solid: Bool) -> (blur: Double, tint: Double, surface: Double) {
        if solid { return (1, 1, 1) }
        let t = min(1, max(0, transparency / 100))
        return (blur: max(0, 1 - t / 0.6), tint: 1 - 0.92 * t, surface: max(0.12, 1 - 0.88 * t))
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
        let g = Glass.levels(transparency, solid: solid)
        ZStack {
            if g.blur > 0, !solid {
                VisualEffectBlur(material: t.isDark ? .hudWindow : .popover).opacity(g.blur)
            }
            t.panel.opacity(g.tint)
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
        .environment(\.wkSurface, Glass.levels(viewModel.transparencyPercent, solid: viewModel.isFocusMode).surface)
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
                } else if vm.showSessionSetup {
                    SessionSetupView(vm: vm)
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
        .overlay(ResizeCorners())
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
    @State private var confirmEnd = false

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
                       help: keyHelp(vm.isRecording ? "Stop listening" : "Start listening", .toggleListening),
                       tint: vm.isRecording ? Color(hex: 0xEF4444) : nil) { vm.toggleRecording() }
            if !vm.showSessionSetup {
                if confirmEnd {
                    Text("End session?").font(.system(size: 12, weight: .medium)).foregroundColor(t.text2)
                    Button("End") { confirmEnd = false; vm.endSession() }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color(hex: 0xEF4444)))
                    Button("Cancel") { confirmEnd = false }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(t.chip))
                } else {
                    IconButton(systemName: "power", help: keyHelp("End this session", .endSession)) { confirmEnd = true }
                }
            }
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
            IconButton(systemName: "xmark", help: keyHelp("Hide overlay", .toggleOverlay)) { vm.close() }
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
            if ScreenBar.isVisible(vm) {
                ScreenBar(vm: vm).padding(.horizontal, 16).padding(.bottom, 10)
            }
            AutoAnswerNote(vm: vm).padding(.horizontal, 16).padding(.bottom, 6)
            // Hidden when Settings › Appearance › Show live transcript is off
            if vm.showLiveTranscript, vm.isRecording || !vm.liveRound.isEmpty {
                LiveRoundView(vm: vm, maxHeight: vm.selectedEntry == nil ? 220 : 110)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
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
                        Text("When you're asked something, press \(keyLabel(.assist).isEmpty ? "Assist" : keyLabel(.assist)) or type the question below.")
                            .font(.system(size: 13.5)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
                    }
                    Button { vm.requestWhatShouldISay() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("What should I say?")
                            Text(keyLabel(.assist)).font(.system(size: 11, design: .monospaced)).opacity(0.7)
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
                            Text(keyLabel(.toggleListening)).font(.system(size: 11, design: .monospaced)).opacity(0.6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 46))
                }

                if !vm.hasAPIKey {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "key").font(.system(size: 12)).foregroundColor(t.warn)
                        Text("No AI key yet, so answers come from the small offline library. Add a Gemini or Claude key in Settings.")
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
    @ObservedObject private var keys = ShortcutStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SectionLabel(text: "Answer \(vm.selectedIndex + 1) of \(vm.qaHistory.count) · \(entry.sessionTime)")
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
                navButton("chevron.left", keys.help("Previous answer", .previousAnswer), enabled: vm.selectedIndex > 0) { vm.selectPrevious() }
                navButton("chevron.right", keys.help("Next answer", .nextAnswer), enabled: !vm.isOnLatest) { vm.selectNext() }
            }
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

                    if !a.code.isEmpty {
                        CodeBlock(code: a.code, language: a.codeLanguage, fontSize: 13)
                    }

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

    @ObservedObject private var keys = ShortcutStore.shared
    private let actions: [(String, String, ShortcutAction)] = [
        ("Shorter", "shorter", .shorter), ("Example", "example", .example),
        ("Go deeper", "deeper", .deeper), ("Show code", "code", .code),
        ("Read screen", "screen", .readScreen), ("Copied", "clipboard", .askClipboard)
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(actions, id: \.1) { label, key, action in
                Button {
                    switch key {
                    case "screen": vm.askAboutScreen()
                    case "clipboard": vm.askAboutClipboard()
                    default: vm.refine(key)
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                        if !keys.label(action).isEmpty { KeyHint(text: keys.label(action)) }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.btn))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(t.btnBorder, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(disabled && key != "screen" && key != "clipboard")
                .opacity(disabled && key != "screen" && key != "clipboard" ? 0.5 : 1)
            }
        }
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
                TextField(keyLabel(.assist).isEmpty ? "Ask anything" : "Ask anything, or press \(keyLabel(.assist))", text: $vm.userInputText)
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
                .help(vm.userInputText.isEmpty ? keyHelp("What should I say?", .assist) : "Send")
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
            Text("Answers will appear here.")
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
                            // Show the answer, not the transcript that was sent —
                            // the live transcript lives in one place only.
                            Text(item.isLoading ? "Writing answer…" : (item.answer?.sayThis ?? "Answer"))
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundColor(t.text)
                                .lineLimit(showPreview ? 3 : 2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? t.sel : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(item.id)
            }
        }
    }
}

/// Scrollable history with a visible scroll bar that keeps the selected question in view
@available(macOS 14.2, *)
struct HistoryList: View {
    @ObservedObject var vm: OverlayViewModel
    var showPreview: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 2) { HistoryRows(vm: vm, showPreview: showPreview) }
            }
            .onChange(of: vm.selectedIndex) { _, i in
                guard vm.qaHistory.indices.contains(i) else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(vm.qaHistory[i].id, anchor: .center) }
            }
        }
    }
}

/// ▲ ▼ (previous / next answer) and jumps to the newest / oldest question
@available(macOS 14.2, *)
struct HistoryNavButtons: View {
    @ObservedObject var vm: OverlayViewModel
    @ObservedObject private var keys = ShortcutStore.shared
    @Environment(\.wk) private var t

    var body: some View {
        HStack(spacing: 2) {
            button("arrow.up.to.line", "Newest question", enabled: !vm.isOnLatest) { vm.selectLatest() }
            button("chevron.up", keys.help("Newer answer", .nextAnswer), enabled: !vm.isOnLatest) { vm.selectNext() }
            button("chevron.down", keys.help("Older answer", .previousAnswer), enabled: vm.selectedIndex > 0) { vm.selectPrevious() }
            button("arrow.down.to.line", "Oldest question", enabled: vm.selectedIndex > 0) { vm.selectOldest() }
        }
    }

    private func button(_ icon: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(enabled ? t.text2 : t.text3.opacity(0.4))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(t.chip.opacity(enabled ? 1 : 0.4)))
        }
        .buttonStyle(.plain).disabled(!enabled).help(help)
    }
}

@available(macOS 14.2, *)
struct HistorySidebar: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // ISSUE: the list of earlier questions could not be scrolled in any visible way and had no
            //        buttons/shortcuts, so older questions were hard to reach.
            // CAUSE: the ScrollView hid its scroll bar, and nothing kept the selected question in view.
            // FIX:   visible scroll bar, ▲/▼ buttons (previous/next answer, same shortcuts ⌘[ / ⌘]),
            //        Newest/Oldest jumps, and the list scrolls itself to the selected question.
            HStack(spacing: 4) {
                SectionLabel(text: "\(vm.qaHistory.count) questions")
                Spacer(minLength: 4)
                HistoryNavButtons(vm: vm)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.top, 10).padding(.bottom, 6)
            HistoryList(vm: vm, showPreview: false).padding(.horizontal, 8)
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
                HistoryNavButtons(vm: vm)
                Button("Export notes") { vm.exportTranscript() }.buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            HistoryList(vm: vm, showPreview: true).padding(8)
            Rectangle().fill(t.divider).frame(height: 1)
            HStack(spacing: 14) {
                KeyHint(text: "\(keyLabel(.previousAnswer)) previous")
                KeyHint(text: "\(keyLabel(.nextAnswer)) next")
                KeyHint(text: "\(keyLabel(.assist)) ask")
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
    @AppStorage("wk.vocab") private var vocab = ""
    @State private var shortcutsExpanded = false
    @ObservedObject private var sessionContext = SessionContext.shared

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
                    sessionContextCard
                    screenClipboardCard
                    techTerms
                    shortcuts
                    appearance
                    answers
                    audio
                    privacy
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

    private var sessionContextCard: some View {
        card("Session context") {
            Text("Your resume, the job description and notes for this call. Answers use them until you quit.")
                .font(.system(size: 12)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
            row(sessionContext.summary) {
                Button(sessionContext.isEmpty ? "Add context" : "Edit") {
                    vm.showSettings = false
                    vm.openSessionSetup()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    @State private var screenAllowed = ScreenReader.hasPermission

    private var screenClipboardCard: some View {
        card("Screen & clipboard") {
            Text("Read my screen (\(keyLabel(.readScreen).isEmpty ? "no shortcut" : keyLabel(.readScreen))) takes one silent snapshot of the screen under your mouse, leaving out this window, and answers about it: code, diagrams, errors, anything they show you. Answer about what I copied (\(keyLabel(.askClipboard).isEmpty ? "no shortcut" : keyLabel(.askClipboard))) only reads something you copied after the session started.")
                .font(.system(size: 12)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
            ScreenPermissionBox(allowed: $screenAllowed)
        }
        .onAppear { screenAllowed = ScreenReader.hasPermission }
    }

    private var techTerms: some View {
        card("Your tech terms") {
            Text("Words the transcriber should always spell right — your stack, company or product names. Comma separated. Vue.js, Vuex, .NET, BFF, React, Kubernetes and other common ones are built in.")
                .font(.system(size: 12)).foregroundColor(t.text2).fixedSize(horizontal: false, vertical: true)
            TextField("e.g. Pinia, Nuxt, Razorpay, Snowflake", text: $vocab, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundColor(t.text)
                .lineLimit(2...4)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.input))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(t.border, lineWidth: 1))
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
                Slider(value: $vm.transparencyPercent, in: 0...100, step: 1).tint(t.accent)
            }
            row(keyHelp("Focus mode (solid)", .focusMode)) {
                Toggle("", isOn: Binding(get: { vm.isFocusMode }, set: { _ in vm.toggleFocusMode() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                row("Show live transcript") {
                    Toggle("", isOn: $vm.showLiveTranscript).toggleStyle(.switch).labelsHidden().tint(t.accent)
                }
                Text("Off hides the You / Them text. It still listens, and answers work the same.")
                    .font(.system(size: 11)).foregroundColor(t.text3)
                    .fixedSize(horizontal: false, vertical: true)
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
            if vm.autoAnswer {
                row("Also answer when I ask (test with your own voice)") {
                    Toggle("", isOn: $vm.autoAnswerOnMyVoice).toggleStyle(.switch).labelsHidden().tint(t.accent)
                }
                Text("Off: only the other person's questions trigger an answer. Turn on to try it by speaking into your mic.")
                    .font(.system(size: 11)).foregroundColor(t.text3).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Wait after the question").font(.system(size: 12.5)).foregroundColor(t.text2)
                        Spacer()
                        Text(vm.autoAnswerDelay == 0 ? "No wait" : String(format: "%.1f s", vm.autoAnswerDelay))
                            .font(.system(size: 12, design: .monospaced)).foregroundColor(t.text2)
                    }
                    Slider(value: $vm.autoAnswerDelay, in: 0...5, step: 0.5).tint(t.accent)
                    Text("After the question is transcribed, it waits this long. If they keep talking, the wait starts again. Then the answer is written. Up to 5 s.")
                        .font(.system(size: 11)).foregroundColor(t.text3).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // FEATURE: pick the AI (Gemini / Claude / Auto) and keep a key for each.
    // Auto sends every question to both and uses whichever answers first.
    private var aiKey: some View {
        VStack(alignment: .leading, spacing: 12) {
            card("AI provider") {
                Picker("", selection: $vm.provider) {
                    ForEach(TeachingBrain.Provider.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text({
                    switch vm.provider {
                    case .gemini: "Every answer comes from Gemini."
                    case .claude: "Every answer comes from Claude."
                    case .auto: "Each question goes to both. The first good answer is used. Needs both keys to race; with one key it uses that one."
                    }
                }())
                .font(.system(size: 11)).foregroundColor(t.text3).fixedSize(horizontal: false, vertical: true)
            }
            keyCard(title: "Gemini API key", connected: !vm.apiKeyDraft.isEmpty && vm.teachingBrain.hasGeminiKey,
                    draft: $vm.apiKeyDraft, status: vm.apiKeyStatus, checking: vm.apiKeyChecking,
                    paste: vm.pasteAPIKey, save: vm.saveAPIKey,
                    hint: "Get a free key at aistudio.google.com/apikey. The free tier is sometimes overloaded, which makes answers slow.") {
                HStack {
                    Text("Gemini model").font(.system(size: 12)).foregroundColor(t.text2)
                    Spacer()
                    Picker("", selection: $vm.geminiModelChoice) {
                        Text("Automatic (fastest)").tag("auto")
                        ForEach(TeachingBrain.modelCandidates, id: \.self) { Text($0.replacingOccurrences(of: "gemini-", with: "")).tag($0) }
                    }
                    .labelsHidden().frame(width: 170)
                }
            }
            keyCard(title: "Claude API key", connected: vm.teachingBrain.hasClaudeKey,
                    draft: $vm.claudeKeyDraft, status: vm.claudeKeyStatus, checking: vm.claudeKeyChecking,
                    paste: vm.pasteClaudeKey, save: vm.saveClaudeKey,
                    hint: "Paid, billed per use. Create a key at console.anthropic.com") {
                HStack {
                    Text("Claude model").font(.system(size: 12)).foregroundColor(t.text2)
                    Spacer()
                    Picker("", selection: $vm.claudeModel) {
                        ForEach(TeachingBrain.claudeModels, id: \.self) { Text($0.replacingOccurrences(of: "claude-", with: "")).tag($0) }
                    }
                    .labelsHidden().frame(width: 150)
                }
            }
            if let m = vm.aiModelName {
                Text("Last answer from \(m)").font(.system(size: 11)).foregroundColor(t.text3)
            }
        }
    }

    @State private var revealGeminiKey = false
    @State private var revealClaudeKey = false

    private func keyCard<Extra: View>(title: String, connected: Bool, draft: Binding<String>, status: String?,
                                      checking: Bool, paste: @escaping () -> Void, save: @escaping () -> Void,
                                      hint: String, @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        let isClaude = title.hasPrefix("Claude")
        let reveal = isClaude ? $revealClaudeKey : $revealGeminiKey
        return card(title) {
            HStack(spacing: 6) {
                Circle().fill(connected ? t.live : t.warn).frame(width: 7, height: 7)
                Text(connected ? "Key set" : "Not set").font(.system(size: 12)).foregroundColor(t.text2)
            }
            HStack(spacing: 6) {
                Group {
                    if reveal.wrappedValue { TextField("Paste your key", text: draft) }
                    else { SecureField("Paste your key", text: draft) }
                }
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit { save() }
                .accessibilityLabel(title)
                Button { reveal.wrappedValue.toggle() } label: {
                    Image(systemName: reveal.wrappedValue ? "eye.slash" : "eye").font(.system(size: 11)).foregroundColor(t.text3)
                }
                .buttonStyle(.plain)
                .help(reveal.wrappedValue ? "Hide key" : "Show key")
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(t.input))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(t.border, lineWidth: 1))
            HStack(spacing: 8) {
                Button { paste() } label: { Label("Paste from clipboard", systemImage: "doc.on.clipboard") }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Save") { save() }.buttonStyle(SecondaryButtonStyle())
                if checking {
                    ProgressView().controlSize(.small)
                } else if let status {
                    Text(status).font(.system(size: 11.5))
                        .foregroundColor(status == "Saved and verified" ? t.live : t.warn)
                        .lineLimit(2)
                }
            }
            extra()
            Text(hint).font(.system(size: 11)).foregroundColor(t.text3)
        }
    }

    private var audio: some View {
        card("Audio") {
            row(keyHelp("Transcribe me", .muteMe)) {
                LevelMeter(label: "You", level: vm.micLevel, muted: vm.isMuted)
                Toggle("", isOn: Binding(get: { !vm.isMuted }, set: { _ in vm.toggleMute() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
            row(keyHelp("Transcribe them", .muteOthers)) {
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
            row(keyHelp("Hide this window from screen sharing", .shareView)) {
                Toggle("", isOn: Binding(get: { vm.isGhostMode }, set: { _ in vm.toggleGhostMode() }))
                    .toggleStyle(.switch).labelsHidden().tint(t.accent)
            }
        }
    }

    /// Collapsed by default — the full list only opens when asked for
    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { shortcutsExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    Text("Keyboard shortcuts").font(.system(size: 13.5, weight: .semibold)).foregroundColor(t.text)
                    Spacer()
                    Text(shortcutsExpanded ? "Hide" : "Show all").font(.system(size: 12)).foregroundColor(t.text3)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundColor(t.text3)
                        .rotationEffect(.degrees(shortcutsExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if shortcutsExpanded {
                ShortcutEditor(focusWindow: { vm.onFocusWindow?() })
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(t.border, lineWidth: 1))
    }
}

/// Settings list of every feature with a click-to-record shortcut field
@available(macOS 14.2, *)
struct ShortcutEditor: View {
    var focusWindow: () -> Void = {}
    @ObservedObject private var store = ShortcutStore.shared
    @Environment(\.wk) private var t

    private let groups = ["Call", "Screen", "Answers", "Scrolling", "Window"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Click a shortcut, then press the new keys (use ⌘, ⌥ or ⌃). Esc cancels, Delete removes it. They work in any app while Who Knows is running.")
                .font(.system(size: 12)).foregroundColor(t.text2)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(groups, id: \.self) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.uppercased())
                        .font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundColor(t.text3)
                    ForEach(ShortcutAction.allCases.filter { $0.group == group }) { action in
                        HStack(spacing: 8) {
                            Text(action.title).font(.system(size: 12.5)).foregroundColor(t.text2)
                            Spacer(minLength: 8)
                            recorder(action)
                            Button { store.reset(action) } label: {
                                Image(systemName: "arrow.uturn.backward").font(.system(size: 10.5))
                                    .foregroundColor(t.text3).frame(width: 18, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help("Reset to default\(action.defaultCombo.map { " (\($0.display))" } ?? " (none)")")
                            .opacity(store.isDefault(action) ? 0 : 1)
                            .disabled(store.isDefault(action))
                        }
                    }
                }
            }
            if let notice = store.notice {
                Text(notice).font(.system(size: 11.5)).foregroundColor(t.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Reset all to defaults") { store.resetAll() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(t.accent)
        }
        .onDisappear { store.recording = nil }
    }

    private func recorder(_ action: ShortcutAction) -> some View {
        let isRecording = store.recording == action
        let label = isRecording ? "Press keys…" : (store.combo(for: action)?.display ?? "Not set")
        return Button {
            store.notice = nil
            store.recording = isRecording ? nil : action
            if !isRecording { focusWindow() }
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .medium, design: isRecording ? .default : .monospaced))
                .foregroundColor(isRecording ? t.onAccent : (store.combo(for: action) == nil ? t.text3 : t.text))
                .padding(.horizontal, 8)
                .frame(minWidth: 84, minHeight: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isRecording ? t.accent : t.chip))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(t.border, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isRecording ? "Press the new keys · Esc cancels · Delete removes" : "Click to change")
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
                    Text(keyLabel(.toggleOverlay)).font(.system(size: 10.5, design: .monospaced)).opacity(0.7)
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
