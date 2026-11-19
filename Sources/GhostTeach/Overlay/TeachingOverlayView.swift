import SwiftUI
import AppKit

// ─────────────────────────────────────────────
// Frosted Glass Blur (NSVisualEffectView)
// Dynamic transparent frosted glass overlay with 9-slice mask
// ─────────────────────────────────────────────
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var cornerRadius: CGFloat = 16

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        applyRoundedMask(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        nsView.wantsLayer = true
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.masksToBounds = true
        applyRoundedMask(to: nsView)
    }

    private func applyRoundedMask(to view: NSVisualEffectView) {
        let dimension = max(32, cornerRadius * 2 + 2)
        let maskSize = NSSize(width: dimension, height: dimension)
        let maskImage = NSImage(size: maskSize, flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: self.cornerRadius, yRadius: self.cornerRadius)
            NSColor.black.setFill()
            path.fill()
            return true
        }
        maskImage.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        maskImage.resizingMode = .stretch
        view.maskImage = maskImage
    }
}

// ─────────────────────────────────────────────
// Who Knows Logo View (W?K)
// ─────────────────────────────────────────────
public struct WhoKnowsLogoView: View {
    public var size: CGFloat = 20

    public init(size: CGFloat = 20) {
        self.size = size
    }

    public var body: some View {
        if let image = loadLogoImage() {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: max(3, size * 0.22)))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.black)
                    .frame(width: size, height: size)
                Text("W?K")
                    .font(.system(size: size * 0.40, weight: .black, design: .rounded))
                    .foregroundColor(.white)
            }
        }
    }

    private func loadLogoImage() -> NSImage? {
        let appBundlePath = Bundle.main.bundlePath + "/Contents/Resources/AppLogo.png"
        if let img = NSImage(contentsOfFile: appBundlePath) { return img }
        let directPath = "/Applications/Who Knows.app/Contents/Resources/AppLogo.png"
        if let img = NSImage(contentsOfFile: directPath) { return img }
        let sourcePath = "/Users/deepakrawat/GhostTeach/Resources/AppLogo.png"
        return NSImage(contentsOfFile: sourcePath)
    }
}

// ─────────────────────────────────────────────
// Skeleton Loader View (AI Query In-Flight)
// ─────────────────────────────────────────────
struct SkeletonLoaderView: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 14, height: 14)
                Text("Sending transcription to AI...")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.cyan.opacity(0.85))
            }
            .padding(.bottom, 2)

            ForEach(0..<4) { i in
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                Color.white.opacity(0.08),
                                Color.cyan.opacity(0.24),
                                Color.white.opacity(0.08)
                            ]),
                            startPoint: UnitPoint(x: phase - 1, y: 0.5),
                            endPoint: UnitPoint(x: phase, y: 0.5)
                        )
                    )
                    .frame(height: 12)
                    .frame(maxWidth: i == 3 ? 150 : .infinity)
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .onAppear {
            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                phase = 2.0
            }
        }
    }
}

// ─────────────────────────────────────────────
// AI Advice Panel
// Collapsible Question + Skeleton Loader + Response
// ─────────────────────────────────────────────
@available(macOS 14.2, *)
struct AIAdvicePanel: View {
    @ObservedObject var viewModel: OverlayViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Header: Sparkles Title + Copy & Close
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .foregroundColor(.cyan)
                        .font(.system(size: 11, weight: .bold))
                    Text("AI CO-PILOT")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.cyan)
                }

                Spacer()

                if !viewModel.isGeneratingAdvice && !viewModel.aiAdvice.isEmpty {
                    Button(action: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(viewModel.aiAdvice, forType: .string)
                    }) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .help("Copy to clipboard")
                }

                Button(action: {
                    viewModel.dismissAdvice()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }

            // Collapsible Question Header
            if !viewModel.latestQuestion.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            viewModel.isQuestionCollapsed.toggle()
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.isQuestionCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.yellow)

                            Text("Context:")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.yellow)

                            if viewModel.isQuestionCollapsed {
                                Text(viewModel.latestQuestion)
                                    .font(.system(size: 9))
                                    .foregroundColor(.white.opacity(0.70))
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    if !viewModel.isQuestionCollapsed {
                        Text(viewModel.latestQuestion)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .lineSpacing(2)
                            .padding(6)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(Color.yellow.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            // Body: Skeleton while in-flight, or Answer below
            if viewModel.isGeneratingAdvice {
                SkeletonLoaderView()
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("WHAT YOU SHOULD SAY")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.cyan.opacity(0.85))

                        Text(viewModel.aiAdvice)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.cyan.opacity(0.28), lineWidth: 1)
        )
    }
}

// ─────────────────────────────────────────────
// Settings Card View (Live Transparency Slider)
// ─────────────────────────────────────────────
@available(macOS 14.2, *)
struct SettingsCardView: View {
    @ObservedObject var viewModel: OverlayViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape.fill")
                        .foregroundColor(.cyan)
                        .font(.system(size: 11))
                    Text("TRANSPARENCY SETTINGS")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                }

                Spacer()

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.showSettingsPopover = false
                    }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }

            // Interactive Slider Section
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Background Transparency")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))

                    Spacer()

                    Text("\(Int(viewModel.transparencyPercent))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.cyan)
                }

                // Smooth Live Slider
                Slider(value: $viewModel.transparencyPercent, in: 0...99, step: 1)
                    .tint(.cyan)

                // Quick Presets
                HStack(spacing: 5) {
                    ForEach([0, 50, 75, 93, 99], id: \.self) { val in
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                viewModel.transparencyPercent = Double(val)
                            }
                        }) {
                            Text(val == 0 ? "Solid" : "\(val)%")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(Int(viewModel.transparencyPercent) == val ? .black : .white.opacity(0.8))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Int(viewModel.transparencyPercent) == val ? Color.cyan : Color.white.opacity(0.08))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Other Person Options
            VStack(alignment: .leading, spacing: 6) {
                Text("OTHER PERSON OPTIONS")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white.opacity(0.40))

                // Toggle 1: Other Person Audio Capture
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isOthersMuted ? "person.slash.fill" : "person.wave.2.fill")
                            .font(.system(size: 10))
                            .foregroundColor(viewModel.isOthersMuted ? .red : .orange)
                        Text("Capture Other Person:")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    Spacer()
                    Button(action: {
                        viewModel.toggleOthersMute()
                    }) {
                        Text(viewModel.isOthersMuted ? "Disabled" : "Active")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(viewModel.isOthersMuted ? .red : .orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(viewModel.isOthersMuted ? Color.red.opacity(0.15) : Color.orange.opacity(0.18))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // Toggle 2: Visibility to Other Person (Screen Share / Stealth)
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isGhostMode ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 10))
                            .foregroundColor(viewModel.isGhostMode ? .cyan : .green)
                        Text("Share View with Other Person:")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    Spacer()
                    Button(action: {
                        viewModel.toggleGhostMode()
                    }) {
                        Text(viewModel.isGhostMode ? "Hidden" : "Visible")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(viewModel.isGhostMode ? .cyan : .green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(viewModel.isGhostMode ? Color.cyan.opacity(0.15) : Color.green.opacity(0.20))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Quick Reference of Hotkeys
            VStack(alignment: .leading, spacing: 3) {
                Text("KEYBOARD SHORTCUTS")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white.opacity(0.40))

                HStack {
                    Text("Show:")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.55))
                    Text("Tab + S (twice)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.9))
                }
                HStack {
                    Text("Hide:")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.55))
                    Text("Tab + H")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.9))
                }
                HStack {
                    Text("Focus (0%):")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.55))
                    Text("Tab + F")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.9))
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(12)
        .frame(width: 280)
        .background(Color(red: 0.10, green: 0.11, blue: 0.15).opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 6)
    }
}

// ─────────────────────────────────────────────
// Master Overlay View — Who Knows
// Displays strictly separated Me / Others Whisper streams
// Dynamic Translucent Frosted Glass UI (Width 700, Height 350)
// ─────────────────────────────────────────────

@available(macOS 14.2, *)
public struct TeachingOverlayView: View {
    @ObservedObject public var viewModel: OverlayViewModel
    @FocusState private var isFieldFocused: Bool

    public init(viewModel: OverlayViewModel) {
        self.viewModel = viewModel
    }

    private var effectiveTransparency: Double {
        if viewModel.isFocusMode {
            return 0.0
        }
        return viewModel.transparencyPercent
    }

    private var currentTintOpacity: Double {
        let opacity = (100.0 - effectiveTransparency) / 100.0
        return max(0.01, min(opacity, 1.0))
    }

    private var currentBlurOpacity: Double {
        let opacity = (100.0 - effectiveTransparency) / 100.0
        return max(0.04, min(opacity * 1.8, 1.0))
    }

    public var body: some View {
        Group {
            if viewModel.isCollapsed {
                collapsedPillView
            } else {
                mainHUDView
            }
        }
        .preferredColorScheme(.dark)
    }

    // ══════════════════════════════════════════════
    // 1. COLLAPSED FLOATING PILL
    // ══════════════════════════════════════════════
    private var collapsedPillView: some View {
        HStack(spacing: 8) {
            WhoKnowsLogoView(size: 18)

            Circle()
                .fill(viewModel.isMuted ? Color.red : Color.green)
                .frame(width: 6, height: 6)

            Text(viewModel.formattedDuration)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.85))

            if let last = viewModel.dialogueList.last {
                Text("\(last.speaker): \(last.text)")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            } else {
                Text(viewModel.isMuted ? "Muted" : "Listening...")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.6))
            }

            Spacer(minLength: 4)

            Button(action: {
                viewModel.toggleCollapsed()
            }) {
                Text("Open")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.cyan)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            ZStack {
                VisualEffectBlur(material: .underWindowBackground, blendingMode: .behindWindow, cornerRadius: 24)
                    .opacity(currentBlurOpacity)
                Capsule()
                    .fill(Color.black.opacity(currentTintOpacity))
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    // ══════════════════════════════════════════════
    // 2. MAIN HUD VIEW (Direct Main Content — Zero Headers, 93% Transparent)
    // ══════════════════════════════════════════════
    private var mainHUDView: some View {
        VStack(spacing: 0) {
            // ── Top Row: "What should I say?" Button on Top ──
            topButtonArea
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)

            Divider()
                .background(Color.white.opacity(0.06))

            // ── Direct to Main Content: Live Timeline Feed & AI Advice ──
            HStack(spacing: 10) {
                // Left: Dedicated Live Dialogue Feed (Updates in-place)
                centerTimelineFeed
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right: AI Advice Panel (Width ~290 pt, Fixed Height)
                if viewModel.showAdviceCard {
                    AIAdvicePanel(viewModel: viewModel)
                        .frame(width: 290)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxHeight: .infinity)

            Divider()
                .background(Color.white.opacity(0.06))

            // ── Footer: Text Input in Center ──
            bottomActionArea
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .frame(width: 700, height: 350)
        .background(
            Group {
                if viewModel.isFocusMode {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(red: 0.08, green: 0.09, blue: 0.12))
                } else {
                    ZStack {
                        VisualEffectBlur(material: .underWindowBackground, blendingMode: .behindWindow, cornerRadius: 16)
                            .opacity(currentBlurOpacity)

                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.black.opacity(currentTintOpacity))
                    }
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(viewModel.isFocusMode ? Color.cyan.opacity(0.50) : Color.white.opacity(0.14), lineWidth: viewModel.isFocusMode ? 1.5 : 1)
        )
        .overlay(alignment: .topTrailing) {
            if viewModel.showSettingsPopover {
                SettingsCardView(viewModel: viewModel)
                    .padding(.top, 42)
                    .padding(.trailing, 10)
                    .transition(.scale(scale: 0.95, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .onChange(of: viewModel.isFocusMode) { isFocused in
            if isFocused {
                isFieldFocused = true
            }
        }
    }

    // ── Top Button Area: "What should I say?" Button on Top of the Overlay ──
    private var topButtonArea: some View {
        HStack {
            // Interactive Stream Mute/Enable Toggles (Me & Others)
            HStack(spacing: 8) {
                // Me Mic Toggle
                Button(action: {
                    viewModel.toggleMute()
                }) {
                    HStack(spacing: 3) {
                        Text(viewModel.isMuted ? "👤🔇" : "👤")
                            .font(.system(size: 8))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(viewModel.isMuted ? Color.red.opacity(0.5) : (viewModel.micLevel > 0.05 ? Color.cyan : Color.white.opacity(0.15)))
                            .frame(width: max(4, CGFloat(viewModel.micLevel * 20)), height: 4)
                    }
                }
                .buttonStyle(.plain)
                .help(viewModel.isMuted ? "Me: Muted (Click to enable)" : "Me: Active (Click to mute)")

                // Other Person Audio Capture Toggle
                Button(action: {
                    viewModel.toggleOthersMute()
                }) {
                    HStack(spacing: 3) {
                        Text(viewModel.isOthersMuted ? "🎓🔇" : "🎓")
                            .font(.system(size: 8))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(viewModel.isOthersMuted ? Color.red.opacity(0.5) : (viewModel.systemAudioLevel > 0.05 ? Color.orange : Color.white.opacity(0.15)))
                            .frame(width: max(4, CGFloat(viewModel.systemAudioLevel * 20)), height: 4)
                    }
                }
                .buttonStyle(.plain)
                .help(viewModel.isOthersMuted ? "Other Person: Disabled (Click to enable)" : "Other Person: Active (Click to disable)")
            }

            Spacer()

            // PRIMARY BUTTON ON TOP: "What should I say?"
            Button(action: {
                viewModel.requestWhatShouldISay()
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("What should I say?")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .background(
                    LinearGradient(
                        colors: [Color.cyan, Color(red: 0.35, green: 0.80, blue: 1.0)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(Capsule())
                .shadow(color: Color.cyan.opacity(0.4), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)
            .help("Get live AI guidance on what to say (⌘K)")

            Spacer()

            // Focus Mode Toggle (Tab+F or ⌥F)
            Button(action: {
                viewModel.toggleFocusMode()
            }) {
                HStack(spacing: 3) {
                    Image(systemName: viewModel.isFocusMode ? "viewfinder.circle.fill" : "viewfinder")
                        .font(.system(size: 10))
                    Text(viewModel.isFocusMode ? "0% Translucent" : "Focus")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundColor(viewModel.isFocusMode ? .black : .white.opacity(0.70))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(viewModel.isFocusMode ? Color.cyan : Color.white.opacity(0.08))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Toggle Focus Mode (0% transparency) (Tab+F or ⌥F)")

            // Settings Button (Gear icon)
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.showSettingsPopover.toggle()
                }
            }) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11))
                    .foregroundColor(viewModel.showSettingsPopover ? .cyan : .white.opacity(0.65))
                    .frame(width: 22, height: 22)
                    .background(viewModel.showSettingsPopover ? Color.cyan.opacity(0.18) : Color.white.opacity(0.06))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Transparency slider & settings")

            // Close Button
            Button(action: {
                NSApp.sendAction(#selector(GhostTeachAppDelegate.toggleOverlay), to: nil, from: nil)
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.50))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Close overlay (⌘\\)")
        }
    }

    // ── Center Live Timeline Feed (Updates in-place) ──
    private var centerTimelineFeed: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 7) {
                    if viewModel.dialogueList.isEmpty {
                        VStack(spacing: 8) {
                            Spacer(minLength: 35)
                            Image(systemName: "waveform.and.person.filled")
                                .font(.system(size: 24))
                                .foregroundColor(.cyan.opacity(0.8))
                            Text("Dual-Stream Whisper Active")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundColor(.white.opacity(0.9))
                            Text("Microphone and browser meeting audio are captured in isolated streams.")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.55))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                            Spacer(minLength: 35)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        ForEach(viewModel.dialogueList) { item in
                            let isMe = (item.speaker == "Me")
                            HStack(alignment: .top, spacing: 8) {
                                // Speaker Badge
                                HStack(spacing: 3) {
                                    Text(isMe ? "👤" : "🎓")
                                        .font(.system(size: 8))
                                    Text(isMe ? "ME" : "OTHERS")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .foregroundColor(isMe ? .cyan : .orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(isMe ? Color.cyan.opacity(0.2) : Color.orange.opacity(0.2))
                                .clipShape(Capsule())

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(item.formattedTime)
                                            .font(.system(size: 8, design: .monospaced))
                                            .foregroundColor(.white.opacity(0.40))
                                        Spacer()
                                    }
                                    Text(item.text)
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundColor(.white.opacity(0.92))
                                        .lineSpacing(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isMe ? Color.blue.opacity(0.08) : Color.orange.opacity(0.07))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .id(item.id)
                        }
                    }
                }
                .onChange(of: viewModel.dialogueList.count) { _ in
                    if let last = viewModel.dialogueList.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    // ── Bottom Action Area ──
    // ── Bottom Action Area: Text Input in the Center ──
    private var bottomActionArea: some View {
        HStack(spacing: 8) {
            // Left: Record & Mute
            HStack(spacing: 6) {
                Button(action: {
                    viewModel.toggleRecording()
                }) {
                    Image(systemName: viewModel.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 11))
                        .foregroundColor(viewModel.isRecording ? .red : .green)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(viewModel.isRecording ? "Stop recording (⌘⏎)" : "Start recording (⌘⏎)")

                // Me Mute Button
                Button(action: {
                    viewModel.toggleMute()
                }) {
                    Image(systemName: viewModel.isMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 10))
                        .foregroundColor(viewModel.isMuted ? .red : .cyan)
                        .frame(width: 26, height: 26)
                        .background(viewModel.isMuted ? Color.red.opacity(0.15) : Color.white.opacity(0.05))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Mute / Unmute Me (⌘M)")

                // Other Person Audio Capture Button
                Button(action: {
                    viewModel.toggleOthersMute()
                }) {
                    Image(systemName: viewModel.isOthersMuted ? "person.slash.fill" : "person.wave.2.fill")
                        .font(.system(size: 10))
                        .foregroundColor(viewModel.isOthersMuted ? .red : .orange)
                        .frame(width: 26, height: 26)
                        .background(viewModel.isOthersMuted ? Color.red.opacity(0.15) : Color.white.opacity(0.05))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Enable / Disable audio for the other person (⌘⇧M)")
            }

            // Center: Text Input Field
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.40))

                TextField("Ask AI or add context...", text: $viewModel.userInputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundColor(.white)
                    .focused($isFieldFocused)
                    .onSubmit {
                        viewModel.submitCustomQuery()
                    }

                if !viewModel.userInputText.isEmpty {
                    Button(action: {
                        viewModel.submitCustomQuery()
                    }) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.cyan)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )

            // Right: Export & Minimize
            HStack(spacing: 6) {
                Button(action: {
                    viewModel.exportTranscript()
                }) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.05))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Export meeting transcript to Desktop")

                Button(action: {
                    viewModel.toggleCollapsed()
                }) {
                    Image(systemName: "minus")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.55))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Collapse to pill (⌘\\)")
            }
        }
    }
}
