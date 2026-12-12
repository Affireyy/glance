import SwiftUI
import AppKit

// MARK: - Shortcut recorder

final class RecorderField: NSButton {
    var shortcut: Shortcut? { didSet { refresh() } }
    var other: Shortcut?
    var allowsClear = false
    var onChange: (String) -> Void = { _ in }

    private var recording = false { didSet { refresh() } }
    private var notice: String? { didSet { refresh() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(clicked)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 150, height: super.intrinsicContentSize.height)
    }

    private func refresh() {
        if let notice { title = notice }
        else if recording { title = "Press shortcut…" }
        else { title = shortcut?.display ?? "Click to set" }
    }

    @objc private func clicked() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        window?.makeFirstResponder(self)
        HotKeyManager.shared.suspend()
    }

    private func stop() {
        guard recording else { return }
        recording = false
        HotKeyManager.shared.resume()
    }

    override func resignFirstResponder() -> Bool {
        stop()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stop() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        handle(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if recording { handle(event) } else { super.keyDown(with: event) }
    }

    private func handle(_ event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        if event.keyCode == 53 { stop(); return }                     // Esc cancels
        if plain, allowsClear, event.keyCode == 51 || event.keyCode == 117 { // Delete clears
            shortcut = nil
            onChange("")
            stop()
            return
        }
        guard let new = Shortcut(event: event) else { NSSound.beep(); return }
        if new == other {
            NSSound.beep()
            notice = "Already in use"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.notice = nil }
            return
        }
        shortcut = new
        onChange(new.raw)
        stop()
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    @Binding var raw: String
    var other: String
    var allowsClear = false

    func makeNSView(context: Context) -> RecorderField { RecorderField(frame: .zero) }

    func updateNSView(_ field: RecorderField, context: Context) {
        field.shortcut = Shortcut(raw: raw)
        field.other = Shortcut(raw: other)
        field.allowsClear = allowsClear
        let binding = $raw
        field.onChange = { binding.wrappedValue = $0 }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Bindable private var prefs = Prefs.shared
    private let store = ConversationStore.shared

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: $prefs.launchAtLogin)
            }

            Section {
                LabeledContent("Ask about screen") {
                    ShortcutRecorder(raw: $prefs.askShortcut, other: prefs.openShortcut)
                        .frame(width: 150, height: 24)
                }
                LabeledContent("Open conversations") {
                    ShortcutRecorder(raw: $prefs.openShortcut, other: prefs.askShortcut, allowsClear: true)
                        .frame(width: 150, height: 24)
                }
                HStack {
                    Text("Click a field, then press the new combination. Esc cancels; Delete clears the optional one.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { prefs.resetShortcuts() }
                        .buttonStyle(QuietButtonStyle())
                        .foregroundStyle(Color.accentColor)
                }
            } header: {
                Text("Shortcuts")
            }

            Section("Prompt") {
                Toggle("Close when it loses focus", isOn: $prefs.closeOnFocusLoss)
                Picker("Capture", selection: $prefs.captureTarget) {
                    ForEach(CaptureTarget.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Answers") {
                Picker("Style", selection: $prefs.answerStyle) {
                    ForEach(AnswerStyle.allCases) { Text($0.title).tag($0) }
                }
                Text(prefs.answerStyle.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy & data") {
                Toggle("Keep screenshots with conversations", isOn: $prefs.saveScreenshots)
                Text("When off, only the text of each conversation is saved. Screenshots are read and then discarded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent("Stored on this Mac") {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(store.storageBytes), countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.folderURL]) }
                    Spacer()
                    Button("Delete All Conversations…", role: .destructive) { confirmDeleteAll() }
                        .disabled(store.conversations.isEmpty)
                }
            }

            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Glance").font(.headline)
                        Text("Version \(version) · Answers are generated on this Mac")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 560)
    }

    private func confirmDeleteAll() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete all conversations?"
        alert.informativeText = "This removes every conversation and screenshot Glance has stored. It can't be undone."
        alert.addButton(withTitle: "Delete All").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            Navigation.shared.selection = nil
            store.deleteAll()
        }
    }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            let host = NSHostingController(rootView: SettingsView())
            host.sizingOptions = []
            w.contentViewController = host
            w.title = "Glance Settings"
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("GlanceSettings")
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
