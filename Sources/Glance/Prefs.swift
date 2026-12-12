import Foundation
import Observation
import ServiceManagement

enum AnswerStyle: String, CaseIterable, Identifiable {
    case brief, balanced, detailed
    var id: String { rawValue }

    var title: String {
        switch self {
        case .brief: "Brief"
        case .balanced: "Balanced"
        case .detailed: "Detailed"
        }
    }
    var summary: String {
        switch self {
        case .brief: "One to three sentences."
        case .balanced: "Short and direct."
        case .detailed: "Fuller answers, with short lists where useful."
        }
    }
    var instruction: String {
        switch self {
        case .brief: "Answer in one to three sentences."
        case .balanced: "Be direct and brief."
        case .detailed: "Give a thorough answer, using short paragraphs or a short list when it helps."
        }
    }
}

enum CaptureTarget: String, CaseIterable, Identifiable {
    case cursor, primary
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cursor: "Display under the cursor"
        case .primary: "Primary display"
        }
    }
}

/// User preferences, persisted in UserDefaults. Hand-written observation (rather than
/// the @Observable macro) so each property can write through to UserDefaults.
@MainActor
final class Prefs: Observable {
    static let shared = Prefs()

    private enum Key {
        static let ask = "shortcut.ask"
        static let open = "shortcut.open"
        static let closeOnFocusLoss = "prompt.closeOnFocusLoss"
        static let captureTarget = "prompt.captureTarget"
        static let answerStyle = "assistant.answerStyle"
        static let saveScreenshots = "storage.saveScreenshots"
    }

    private let registrar = ObservationRegistrar()
    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Key.ask: Shortcut.defaultAsk.raw,
            Key.open: Shortcut.defaultOpen.raw,
            Key.closeOnFocusLoss: true,
            Key.captureTarget: CaptureTarget.cursor.rawValue,
            Key.answerStyle: AnswerStyle.balanced.rawValue,
            Key.saveScreenshots: true,
        ])
    }

    // MARK: Shortcuts

    var askShortcut: String {
        get { registrar.access(self, keyPath: \.askShortcut); return defaults.string(forKey: Key.ask) ?? "" }
        set {
            registrar.withMutation(of: self, keyPath: \.askShortcut) { defaults.set(newValue, forKey: Key.ask) }
            HotKeyManager.shared.reload()
        }
    }

    var openShortcut: String {
        get { registrar.access(self, keyPath: \.openShortcut); return defaults.string(forKey: Key.open) ?? "" }
        set {
            registrar.withMutation(of: self, keyPath: \.openShortcut) { defaults.set(newValue, forKey: Key.open) }
            HotKeyManager.shared.reload()
        }
    }

    var askShortcutValue: Shortcut? { Shortcut(raw: askShortcut) }
    var openShortcutValue: Shortcut? { Shortcut(raw: openShortcut) }

    func resetShortcuts() {
        askShortcut = Shortcut.defaultAsk.raw
        openShortcut = Shortcut.defaultOpen.raw
    }

    // MARK: Behavior

    var closeOnFocusLoss: Bool {
        get { registrar.access(self, keyPath: \.closeOnFocusLoss); return defaults.bool(forKey: Key.closeOnFocusLoss) }
        set { registrar.withMutation(of: self, keyPath: \.closeOnFocusLoss) { defaults.set(newValue, forKey: Key.closeOnFocusLoss) } }
    }

    var captureTarget: CaptureTarget {
        get {
            registrar.access(self, keyPath: \.captureTarget)
            return CaptureTarget(rawValue: defaults.string(forKey: Key.captureTarget) ?? "") ?? .cursor
        }
        set { registrar.withMutation(of: self, keyPath: \.captureTarget) { defaults.set(newValue.rawValue, forKey: Key.captureTarget) } }
    }

    var answerStyle: AnswerStyle {
        get {
            registrar.access(self, keyPath: \.answerStyle)
            return AnswerStyle(rawValue: defaults.string(forKey: Key.answerStyle) ?? "") ?? .balanced
        }
        set { registrar.withMutation(of: self, keyPath: \.answerStyle) { defaults.set(newValue.rawValue, forKey: Key.answerStyle) } }
    }

    var saveScreenshots: Bool {
        get { registrar.access(self, keyPath: \.saveScreenshots); return defaults.bool(forKey: Key.saveScreenshots) }
        set { registrar.withMutation(of: self, keyPath: \.saveScreenshots) { defaults.set(newValue, forKey: Key.saveScreenshots) } }
    }

    // MARK: Login item (the system owns this state, not UserDefaults)

    var launchAtLogin: Bool {
        get { registrar.access(self, keyPath: \.launchAtLogin); return SMAppService.mainApp.status == .enabled }
        set {
            registrar.withMutation(of: self, keyPath: \.launchAtLogin) {
                if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
            }
        }
    }
}
