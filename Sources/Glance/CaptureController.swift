import AppKit
import SwiftUI
import Observation

enum PromptNotice {
    case needsScreenRecording
    case message(String)
}

@MainActor @Observable
final class PromptModel {
    let conversationID = UUID()
    var text = ""
    var thumbnail: NSImage?
    var notice: PromptNotice?
    var answerHeight: CGFloat = 0
    var appeared = false
    var copied = false

    @ObservationIgnored var pendingImage: CGImage?
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onHeight: (CGFloat) -> Void = { _ in }

    func submit() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = conversationID
        guard !question.isEmpty, notice == nil, !Assistant.shared.isBusy(id) else { return }
        text = ""

        // The conversation is only saved once the first question is asked. If the
        // screenshot hasn't finished yet, the capture task saves it when it lands.
        let store = ConversationStore.shared
        if store.conversation(id) == nil {
            store.insert(Conversation(id: id))
            if let image = pendingImage, Prefs.shared.saveScreenshots { store.saveScreenshot(image, for: id) }
            pendingImage = nil
        }
        Task { await Assistant.shared.ask(question, in: id) }
    }

    func copyAnswer(_ answer: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer, forType: .string)
        withAnimation(Motion.quick) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(Motion.quick) { copied = false }
        }
    }

    func openInWindow() {
        let started = ConversationStore.shared.conversation(conversationID) != nil
        HistoryWindowController.shared.show(selecting: started ? conversationID : nil)
        onClose()
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

final class PromptPanel: NSPanel {
    var onResignKey: (() -> Void)?
    var onCancel: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class CaptureController {
    static let shared = CaptureController()

    private var panel: PromptPanel?
    private var model: PromptModel?

    func toggle() {
        if panel != nil { close() } else { start() }
    }

    private func start() {
        let model = PromptModel()
        model.onClose = { [weak self] in self?.close() }
        model.onHeight = { [weak self] in self?.resize(to: $0) }
        self.model = model

        if let reason = Assistant.shared.unavailableReason {
            model.notice = .message(reason)
            present(model)
            return
        }

        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            model.notice = .needsScreenRecording
            present(model)
            return
        }

        // Show the prompt right away so the shortcut feels instant. Glance's own windows
        // are excluded from the capture, so the panel can't end up in the screenshot.
        present(model)

        let id = model.conversationID
        let task = Task { @MainActor () -> String in
            do {
                let image = try await ScreenCapture.captureSelectedDisplay()
                withAnimation(Motion.smooth) {
                    model.thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                }
                model.pendingImage = image
                let store = ConversationStore.shared
                if store.conversation(id) != nil {   // question already asked while we were capturing
                    if Prefs.shared.saveScreenshots { store.saveScreenshot(image, for: id) }
                    model.pendingImage = nil
                }
                return await TextRecognizer.recognize(in: image)
            } catch {
                withAnimation(Motion.smooth) {
                    model.notice = .message("Couldn't capture the screen. \(error.localizedDescription)")
                }
                return ""
            }
        }
        Assistant.shared.registerOCR(task, for: id)
    }

    private func present(_ model: PromptModel) {
        let panel = PromptPanel()
        let host = NSHostingView(rootView: PromptView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        panel.onResignKey = { [weak self] in
            if Prefs.shared.closeOnFocusLoss { self?.close() }
        }
        panel.onCancel = { [weak self] in self?.close() }

        let area = NSScreen.forCapture.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(
            x: area.midX - size.width / 2,
            y: area.maxY - area.height * 0.2 - size.height
        ))

        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            withAnimation(Motion.smooth) { model.appeared = true }
        }
    }

    /// Grows and shrinks the panel downward, keeping its top edge fixed.
    private func resize(to height: CGFloat) {
        guard let panel, height > 1 else { return }
        var frame = panel.frame
        let delta = abs(frame.height - height)
        guard delta > 0.5 else { return }
        frame.origin.y += frame.height - height
        frame.size.height = height
        // Big jumps (answer appearing) animate; small ones (streaming lines) don't, to avoid jitter.
        panel.setFrame(frame, display: true, animate: delta > 24 && !Motion.reduce)
    }

    private func close() {
        if let id = model?.conversationID, ConversationStore.shared.conversation(id) == nil {
            Assistant.shared.discardOCR(for: id)
        }
        panel?.onResignKey = nil
        panel?.orderOut(nil)
        panel = nil
        model = nil
    }
}
