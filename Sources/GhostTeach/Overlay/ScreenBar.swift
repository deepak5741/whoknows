import SwiftUI

/// Row under the answer for screen reading.
/// While screenshots are waiting: "2 screenshots · answering in 3s", Send now / Discard.
/// Always (once screen reading is in use): Find bug · Review · Optimize · Explain, with their keys.
/// A chip pressed while a batch is waiting only changes the job; otherwise it takes a new screenshot.
@available(macOS 14.2, *)
struct ScreenBar: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t
    @ObservedObject private var keys = ShortcutStore.shared

    static func isVisible(_ vm: OverlayViewModel) -> Bool {
        vm.pendingShots > 0 || TeachingBrain.screenModes.contains(vm.selectedEntry?.refinement ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if vm.pendingShots > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 12, weight: .semibold)).foregroundColor(t.accent)
                    Text("\(vm.pendingShots) screenshot\(vm.pendingShots == 1 ? "" : "s") · \(vm.pendingMode.label) · answering in \(vm.shotCountdown)s")
                        .font(.system(size: 12, weight: .medium)).foregroundColor(t.text)
                        .monospacedDigit()
                    Text("Take more to add them").font(.system(size: 11)).foregroundColor(t.text3)
                    Spacer(minLength: 4)
                    Button("Send now") { vm.sendScreenshotsNow() }.buttonStyle(SecondaryButtonStyle(height: 24))
                    Button("Discard") { vm.discardScreenshots() }.buttonStyle(SecondaryButtonStyle(height: 24))
                }
            }
            HStack(spacing: 6) {
                ForEach([OverlayViewModel.ScreenMode.bug, .review, .optimize, .explain]) { mode in
                    chip(mode)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func chip(_ mode: OverlayViewModel.ScreenMode) -> some View {
        let selected = vm.pendingShots > 0 && vm.pendingMode == mode
        let key = keys.label(mode.shortcut)
        return Button {
            if vm.pendingShots > 0 { vm.setScreenMode(mode) } else { vm.askAboutScreen(mode) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: mode.icon).font(.system(size: 11, weight: .medium))
                Text(mode.label).font(.system(size: 12, weight: .medium))
                if !key.isEmpty {
                    Text(key).font(.system(size: 10, weight: .medium, design: .rounded)).foregroundColor(selected ? t.onAccent.opacity(0.8) : t.text3)
                }
            }
            .foregroundColor(selected ? t.onAccent : t.text)
            .padding(.horizontal, 9).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? t.accent : t.btn))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(selected ? Color.clear : t.btnBorder, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(keys.help(mode == .bug ? "Screenshot and find the bug" : mode == .review ? "Screenshot and review the code"
                        : mode == .optimize ? "Screenshot and optimize the code" : "Screenshot and explain the code", mode.shortcut))
    }
}

/// FEATURE: shown while auto-answer is waiting ("Answering in 3s"), with Answer now / Cancel.
/// WHY: with the transcript hidden by default, the user needs to see that a question was heard
///      and that an answer is on its way (and be able to skip the wait or stop it).
@available(macOS 14.2, *)
struct AutoAnswerNote: View {
    @ObservedObject var vm: OverlayViewModel
    @Environment(\.wk) private var t

    var body: some View {
        if vm.autoAnswerCountdown == nil, vm.isRecording, let who = vm.speakingWho {
            // Someone is talking: moving wave, so the user can see something is happening
            HStack(spacing: 8) {
                ListeningWave(color: t.accent)
                Text(who == "Me" ? "Hearing you…" : "Hearing them…")
                    .font(.system(size: 12, weight: .medium)).foregroundColor(t.text2)
                Spacer(minLength: 0)
            }
            .transition(.opacity)
        }
        if let s = vm.autoAnswerCountdown {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.bubble").font(.system(size: 12, weight: .semibold)).foregroundColor(t.accent)
                Text("Heard a question · answering in \(s)s").font(.system(size: 12, weight: .medium))
                    .foregroundColor(t.text).monospacedDigit()
                Spacer(minLength: 4)
                Button("Answer now") { vm.requestWhatShouldISay() }.buttonStyle(SecondaryButtonStyle(height: 24))
                Button("Cancel") { vm.cancelAutoAnswer() }.buttonStyle(SecondaryButtonStyle(height: 24))
            }
        }
    }
}

/// Five bars moving up and down, like an audio wave. Drawn from the clock, so it needs no state.
struct ListeningWave: View {
    let color: Color
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    let h = 4 + 12 * abs(sin(t * 6 + Double(i) * 0.9))
                    Capsule().fill(color).frame(width: 3, height: h)
                }
            }
            .frame(height: 18)
        }
    }
}
