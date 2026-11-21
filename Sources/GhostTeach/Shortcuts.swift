import AppKit
import Combine

// ─────────────────────────────────────────────
// User-configurable keyboard shortcuts
//
// Every feature has an action with a default key combo. Users can record a
// new combo (or clear it) in Settings → Keyboard shortcuts; choices are saved
// in UserDefaults "wk.shortcuts". The app delegate's key monitor looks up
// each key press here, so menus, buttons and hints all follow the user's keys.
// ─────────────────────────────────────────────

struct KeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt16
    /// ⌘ ⌥ ⌃ ⇧ only (NSEvent.ModifierFlags raw value, masked)
    var modifiers: UInt
    /// Printable key name captured when recorded, e.g. "K", "1", "["
    var key: String

    static let relevant: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Self.relevant).rawValue
        self.key = key
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    func matches(_ event: NSEvent) -> Bool {
        event.keyCode == keyCode && event.modifierFlags.intersection(Self.relevant) == flags
    }

    /// "⌃⌥⇧⌘K" in the standard macOS order
    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + (Self.keyName(keyCode) ?? key.uppercased())
    }

    private static func keyName(_ code: UInt16) -> String? {
        switch code {
        case 36, 76: return "↵"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 53: return "⎋"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PgUp"
        case 121: return "PgDn"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return nil
        }
    }

    static func isFunctionKey(_ code: UInt16) -> Bool {
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(code)
    }
}

enum ShortcutAction: String, CaseIterable, Identifiable {
    case toggleListening, assist, muteMe, muteOthers
    case shorter, example, deeper, code, followUp, recap
    case previousAnswer, nextAnswer, copyAnswer
    case scrollUp, scrollDown, scrollLeft, scrollRight
    case sessionContext, endSession
    case readScreen, screenBug, screenReview, screenOptimize, screenExplain, askClipboard
    case toggleOverlay, hideShowAnswers, focusMode, shareView, switchLayout

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggleListening: return "Start / stop listening"
        case .assist: return "What should I say? (Assist)"
        case .muteMe: return "Mute / unmute my mic"
        case .muteOthers: return "Mute / unmute the other person"
        case .shorter: return "Shorter answer"
        case .example: return "Answer with an example"
        case .deeper: return "Go deeper"
        case .code: return "Show code"
        case .followUp: return "Prep the likely follow-up"
        case .recap: return "Recap the call"
        case .previousAnswer: return "Previous answer"
        case .nextAnswer: return "Next answer"
        case .copyAnswer: return "Copy answer"
        case .scrollUp: return "Scroll answer up"
        case .scrollDown: return "Scroll answer down"
        case .scrollLeft: return "Scroll code left"
        case .scrollRight: return "Scroll code right"
        case .sessionContext: return "Session context (resume, role)"
        case .endSession: return "End session"
        case .readScreen: return "Read my screen"
        case .screenBug: return "Screenshot → find the bug"
        case .screenReview: return "Screenshot → review the code"
        case .screenOptimize: return "Screenshot → optimize the code"
        case .screenExplain: return "Screenshot → explain the code"
        case .askClipboard: return "Answer about what I copied"
        case .toggleOverlay: return "Show / hide overlay"
        case .hideShowAnswers: return "Collapse / expand answers"
        case .focusMode: return "Focus mode (solid background)"
        case .shareView: return "Let others see the overlay"
        case .switchLayout: return "Switch Compact / Full layout"
        }
    }

    var group: String {
        switch self {
        case .toggleListening, .assist, .muteMe, .muteOthers, .readScreen, .askClipboard: return "Call"
        case .screenBug, .screenReview, .screenOptimize, .screenExplain: return "Screen"
        case .shorter, .example, .deeper, .code, .followUp, .recap, .previousAnswer, .nextAnswer, .copyAnswer: return "Answers"
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight: return "Scrolling"
        case .sessionContext, .endSession: return "Window"
        case .toggleOverlay, .hideShowAnswers, .focusMode, .shareView, .switchLayout: return "Window"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .toggleListening: return KeyCombo(keyCode: 36, modifiers: .command, key: "↵")
        case .assist: return KeyCombo(keyCode: 40, modifiers: .command, key: "K")
        case .muteMe: return KeyCombo(keyCode: 46, modifiers: .command, key: "M")
        case .muteOthers: return KeyCombo(keyCode: 46, modifiers: [.command, .shift], key: "M")
        case .shorter: return KeyCombo(keyCode: 18, modifiers: .command, key: "1")
        case .example: return KeyCombo(keyCode: 19, modifiers: .command, key: "2")
        case .deeper: return KeyCombo(keyCode: 20, modifiers: .command, key: "3")
        case .code: return KeyCombo(keyCode: 21, modifiers: .command, key: "4")
        case .previousAnswer: return KeyCombo(keyCode: 33, modifiers: .command, key: "[")
        case .nextAnswer: return KeyCombo(keyCode: 30, modifiers: .command, key: "]")
        case .toggleOverlay: return KeyCombo(keyCode: 42, modifiers: .command, key: "\\")
        case .focusMode: return KeyCombo(keyCode: 3, modifiers: .option, key: "F")
        case .shareView: return KeyCombo(keyCode: 5, modifiers: [.command, .shift], key: "G")
        // ⌃⌥ + arrows: free in macOS and browsers, so they're safe to use everywhere
        case .readScreen: return KeyCombo(keyCode: 15, modifiers: [.control, .option], key: "R")
        case .askClipboard: return KeyCombo(keyCode: 9, modifiers: [.control, .option], key: "V")
        // ⌃⌥ + B(ug) / C(ode review) / O(ptimize) / E(xplain)
        case .screenBug: return KeyCombo(keyCode: 11, modifiers: [.control, .option], key: "B")
        case .screenReview: return KeyCombo(keyCode: 8, modifiers: [.control, .option], key: "C")
        case .screenOptimize: return KeyCombo(keyCode: 31, modifiers: [.control, .option], key: "O")
        case .screenExplain: return KeyCombo(keyCode: 14, modifiers: [.control, .option], key: "E")
        case .scrollUp: return KeyCombo(keyCode: 126, modifiers: [.control, .option], key: "↑")
        case .scrollDown: return KeyCombo(keyCode: 125, modifiers: [.control, .option], key: "↓")
        case .scrollLeft: return KeyCombo(keyCode: 123, modifiers: [.control, .option], key: "←")
        case .scrollRight: return KeyCombo(keyCode: 124, modifiers: [.control, .option], key: "→")
        case .followUp, .recap, .copyAnswer, .hideShowAnswers, .switchLayout, .sessionContext, .endSession: return nil
        }
    }
}

@MainActor
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()

    @Published private(set) var combos: [ShortcutAction: KeyCombo] = [:]
    /// The action whose new keys are being recorded in Settings (nil = not recording)
    @Published var recording: ShortcutAction? = nil
    /// Short message shown under the list, e.g. "⌘K moved from Assist"
    @Published var notice: String? = nil

    private let key = "wk.shortcuts"
    /// Actions the user has explicitly cleared (no shortcut)
    private var cleared: Set<String> = []

    private init() { load() }

    func combo(for action: ShortcutAction) -> KeyCombo? { combos[action] }

    /// "⌘K" or "" — for button hints and tooltips
    func label(_ action: ShortcutAction) -> String { combos[action]?.display ?? "" }

    /// "Shorter (⌘1)" style tooltip
    func help(_ text: String, _ action: ShortcutAction) -> String {
        let l = label(action)
        return l.isEmpty ? text : "\(text) (\(l))"
    }

    func action(for event: NSEvent) -> ShortcutAction? {
        combos.first { $0.value.matches(event) }?.key
    }

    func set(_ combo: KeyCombo, for action: ShortcutAction) {
        // One combo → one action: take it away from whatever had it
        if let other = combos.first(where: { $0.value == combo && $0.key != action })?.key {
            combos[other] = nil
            cleared.insert(other.rawValue)
            notice = "\(combo.display) was used by “\(other.title)” — that one now has no shortcut."
        } else {
            notice = nil
        }
        combos[action] = combo
        cleared.remove(action.rawValue)
        save()
    }

    func clear(_ action: ShortcutAction) {
        combos[action] = nil
        cleared.insert(action.rawValue)
        notice = nil
        save()
    }

    func reset(_ action: ShortcutAction) {
        cleared.remove(action.rawValue)
        combos[action] = nil
        if let d = action.defaultCombo { set(d, for: action) } else { save() }
    }

    func resetAll() {
        cleared.removeAll()
        combos = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.compactMap { a in a.defaultCombo.map { (a, $0) } })
        notice = nil
        recording = nil
        save()
    }

    func isDefault(_ action: ShortcutAction) -> Bool { combos[action] == action.defaultCombo }

    /// Called by the key monitor while recording. Returns true when the event was used.
    func capture(_ event: NSEvent) -> Bool {
        guard let action = recording, event.type == .keyDown else { return recording != nil }
        let mods = event.modifierFlags.intersection(KeyCombo.relevant)
        switch event.keyCode {
        case 53 where mods.isEmpty:                      // Esc → cancel
            recording = nil; notice = nil
        case 51 where mods.isEmpty, 117 where mods.isEmpty:   // Delete → remove the shortcut
            clear(action); recording = nil
        default:
            // Need ⌘, ⌥ or ⌃ (or an F-key) so plain typing never triggers features
            guard !mods.intersection([.command, .option, .control]).isEmpty || KeyCombo.isFunctionKey(event.keyCode) else {
                notice = "Add ⌘, ⌥ or ⌃ to the key — plain letters would fire while you type."
                return true
            }
            let name = (event.charactersIgnoringModifiers ?? "").uppercased()
            set(KeyCombo(keyCode: event.keyCode, modifiers: mods, key: name.isEmpty ? "?" : name), for: action)
            recording = nil
        }
        return true
    }

    // MARK: - Persistence

    private struct Saved: Codable {
        var combos: [String: KeyCombo]
        var cleared: [String]
    }

    private func load() {
        var result: [ShortcutAction: KeyCombo] = [:]
        var saved: Saved?
        if let data = UserDefaults.standard.data(forKey: key) {
            saved = try? JSONDecoder().decode(Saved.self, from: data)
        }
        cleared = Set(saved?.cleared ?? [])
        for a in ShortcutAction.allCases {
            if let c = saved?.combos[a.rawValue] { result[a] = c }
            else if !cleared.contains(a.rawValue), let d = a.defaultCombo { result[a] = d }
        }
        // A default can collide with a user's custom combo — the user's choice wins
        for a in ShortcutAction.allCases where saved?.combos[a.rawValue] == nil {
            if let c = result[a], result.contains(where: { $0.key != a && $0.value == c && saved?.combos[$0.key.rawValue] != nil }) {
                result[a] = nil
            }
        }
        combos = result
    }

    private func save() {
        let s = Saved(combos: Dictionary(uniqueKeysWithValues: combos.map { ($0.key.rawValue, $0.value) }),
                      cleared: Array(cleared))
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Current shortcut text for an action, e.g. "⌘K" ("" if none) — for hints in views
@MainActor func keyLabel(_ action: ShortcutAction) -> String { ShortcutStore.shared.label(action) }

/// "Text (⌘K)" or just "Text" when the action has no shortcut
@MainActor func keyHelp(_ text: String, _ action: ShortcutAction) -> String { ShortcutStore.shared.help(text, action) }
