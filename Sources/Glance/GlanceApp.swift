import SwiftUI
import AppKit

@main
struct GlanceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            MenuBarIcon()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { SettingsWindowController.shared.show() }
                    .keyboardShortcut(",")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        HotKeyManager.shared.reload()
        installKeyMonitor()
    }

    /// Clicking the Dock icon (shown only while the conversations window is open) or
    /// relaunching the app brings the conversations window forward.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        HistoryWindowController.shared.show()
        return true
    }

    /// Makes ⌘X/C/V/A/Z, ⌘W and ⌘, work in Glance's windows no matter what the
    /// main menu contains (this is a menu bar app, so it often has a minimal one).
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.subtracting(.shift) == .command,
                  let key = event.charactersIgnoringModifiers?.lowercased(),
                  !(NSApp.keyWindow?.firstResponder is RecorderField)
            else { return event }

            let shift = flags.contains(.shift)
            var action: Selector?
            switch (key, shift) {
            case ("x", false): action = #selector(NSText.cut(_:))
            case ("c", false): action = #selector(NSText.copy(_:))
            case ("v", false): action = #selector(NSText.paste(_:))
            case ("a", false): action = #selector(NSText.selectAll(_:))
            case ("z", false): action = Selector(("undo:"))
            case ("z", true): action = Selector(("redo:"))
            case ("w", false):
                if let window = NSApp.keyWindow, window.styleMask.contains(.closable) {
                    window.performClose(nil)
                    return nil
                }
            case (",", false):
                MainActor.assumeIsolated { SettingsWindowController.shared.show() }
                return nil
            default: break
            }
            guard let action else { return event }
            return NSApp.sendAction(action, to: nil, from: nil) ? nil : event
        }
    }
}

struct MenuBarIcon: View {
    private let assistant = Assistant.shared

    var body: some View {
        let working = !assistant.busy.isEmpty
        Image(systemName: working ? "viewfinder.circle.fill" : "text.viewfinder")
            .symbolEffect(.pulse, isActive: working)
    }
}

struct MenuContent: View {
    @Bindable private var prefs = Prefs.shared

    var body: some View {
        Button("Ask About Screen") { CaptureController.shared.toggle() }
            .shortcut(prefs.askShortcutValue)
        Button("Open Conversations") { HistoryWindowController.shared.show() }
            .shortcut(prefs.openShortcutValue)
        Divider()
        Button("Settings…") { SettingsWindowController.shared.show() }
            .keyboardShortcut(",")
        Toggle("Launch at Login", isOn: $prefs.launchAtLogin)
        Divider()
        Button("Quit Glance") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
