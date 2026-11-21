import SwiftUI

/// Status + steps for the macOS "Screen & System Audio Recording" permission.
/// Used on the first-launch setup screen and in Settings › Screen & clipboard.
@available(macOS 14.2, *)
struct ScreenPermissionBox: View {
    @Binding var allowed: Bool
    var compact = false
    @Environment(\.wk) private var t
    @ObservedObject private var keys = ShortcutStore.shared
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if allowed {
                Label("Screen reading is on. Press \(keys.label(.readScreen).isEmpty ? "the Screen button" : keys.label(.readScreen)) during the call.",
                      systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .medium)).foregroundColor(t.live)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Screen reading is off. macOS needs your OK once.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(t.warn)
                VStack(alignment: .leading, spacing: 4) {
                    step(1, "Click Allow. macOS shows a prompt or opens Settings.")
                    step(2, "In \(ScreenPermission.path), switch on Who Knows. Not in the list? Click + and pick Who Knows in Applications.")
                    step(3, "Click Reopen. macOS only applies the switch after a restart.")
                    step(4, "Switch already ON but this still says off? Turning it off and on doesn't help. Click Fix permission, switch Who Knows on again (not in the list? click + and pick it from Applications), then click Reopen.")
                }
                HStack(spacing: 8) {
                    Button("Allow") { ScreenPermission.allow(); allowed = ScreenPermission.granted }
                        .buttonStyle(SecondaryButtonStyle(height: 28))
                    Button("Open Settings") { ScreenPermission.openSettings() }
                        .buttonStyle(SecondaryButtonStyle(height: 28))
                    Button("Fix permission") { ScreenPermission.resetAndAllow() }
                        .buttonStyle(SecondaryButtonStyle(height: 28))
                        .help("Removes the old Screen Recording entry for Who Knows and asks again")
                    Button("Reopen Who Knows") { ScreenPermission.relaunch() }
                        .buttonStyle(SecondaryButtonStyle(height: 28))
                }
                if !compact {
                    Text("Do this before the call: the macOS prompt could show on a shared screen. From this version on, updates keep the permission.")
                        .font(.system(size: 11)).foregroundColor(t.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onReceive(tick) { _ in allowed = ScreenPermission.granted }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("\(n).").font(.system(size: 11.5, weight: .semibold)).foregroundColor(t.text2)
            Text(text).font(.system(size: 11.5)).foregroundColor(t.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
