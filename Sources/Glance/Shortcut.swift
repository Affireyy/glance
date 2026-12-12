import AppKit
import SwiftUI
import Carbon.HIToolbox

/// A keyboard shortcut, stored as "keyCode:carbonModifiers:label" (empty string = none).
struct Shortcut: Equatable {
    var keyCode: Int
    var modifiers: Int      // Carbon flags: cmdKey, shiftKey, optionKey, controlKey
    var label: String       // What to show for the key, e.g. "Space", "H"

    static let defaultAsk = Shortcut(keyCode: kVK_Space, modifiers: controlKey | optionKey, label: "Space")
    static let defaultOpen = Shortcut(keyCode: kVK_ANSI_H, modifiers: controlKey | optionKey, label: "H")

    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
        kVK_Escape: "Esc", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
    ]

    init(keyCode: Int, modifiers: Int, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    init?(raw: String) {
        let parts = raw.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let code = Int(parts[0]), let mods = Int(parts[1]), !parts[2].isEmpty else { return nil }
        self.init(keyCode: code, modifiers: mods, label: String(parts[2]))
    }

    /// Builds a shortcut from a key event, or nil if it isn't a usable global shortcut.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods = 0
        if flags.contains(.control) { mods |= controlKey }
        if flags.contains(.option) { mods |= optionKey }
        if flags.contains(.shift) { mods |= shiftKey }
        if flags.contains(.command) { mods |= cmdKey }

        let code = Int(event.keyCode)
        let isFunctionKey = Self.functionKeys.contains(code)
        // Plain letters or shift-only combos would hijack normal typing.
        guard isFunctionKey || mods & (controlKey | optionKey | cmdKey) != 0 else { return nil }

        let label = Self.names[code] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !label.isEmpty else { return nil }
        self.init(keyCode: code, modifiers: mods, label: label)
    }

    var raw: String { "\(keyCode):\(modifiers):\(label)" }

    var display: String {
        var s = ""
        if modifiers & controlKey != 0 { s += "⌃" }
        if modifiers & optionKey != 0 { s += "⌥" }
        if modifiers & shiftKey != 0 { s += "⇧" }
        if modifiers & cmdKey != 0 { s += "⌘" }
        return s + label
    }

    // For showing the shortcut next to menu items.
    var keyEquivalent: KeyEquivalent? {
        switch label {
        case "Space": return .space
        case "Return": return .return
        case "Tab": return .tab
        case "Delete": return .delete
        case "Esc": return .escape
        case "←": return .leftArrow
        case "→": return .rightArrow
        case "↑": return .upArrow
        case "↓": return .downArrow
        default:
            guard label.count == 1, let c = label.lowercased().first else { return nil }
            return KeyEquivalent(c)
        }
    }

    var eventModifiers: SwiftUI.EventModifiers {
        var m: SwiftUI.EventModifiers = []
        if modifiers & controlKey != 0 { m.insert(.control) }
        if modifiers & optionKey != 0 { m.insert(.option) }
        if modifiers & shiftKey != 0 { m.insert(.shift) }
        if modifiers & cmdKey != 0 { m.insert(.command) }
        return m
    }
}

extension View {
    @ViewBuilder
    func shortcut(_ shortcut: Shortcut?) -> some View {
        if let shortcut, let key = shortcut.keyEquivalent {
            self.keyboardShortcut(key, modifiers: shortcut.eventModifiers)
        } else {
            self
        }
    }
}
