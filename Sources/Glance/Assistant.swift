import Foundation
import FoundationModels
import Observation

/// Talks to the on-device Apple Intelligence model.
///
/// The Foundation Models framework takes text, not images, so the screenshot is
/// run through Vision OCR first and the model answers from the recognized text.
@MainActor @Observable
final class Assistant {
    static let shared = Assistant()

    private(set) var busy: Set<UUID> = []
    private(set) var statuses: [UUID: String] = [:]
    @ObservationIgnored private var ocr: [UUID: Task<String, Never>] = [:]

    private init() {}

    func isBusy(_ id: UUID) -> Bool { busy.contains(id) }

    /// What the assistant is doing right now ("Reading the screen…", "Thinking…"), while busy.
    func status(for id: UUID) -> String? { statuses[id] }

    var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return "This Mac doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in System Settings to use Glance."
        case .unavailable(.modelNotReady):
            return "The on-device model is still downloading. Try again in a little while."
        case .unavailable:
            return "The on-device model isn't available right now."
        }
    }

    // MARK: OCR bookkeeping

    func registerOCR(_ task: Task<String, Never>, for id: UUID) { ocr[id] = task }
    func discardOCR(for id: UUID) { ocr[id]?.cancel(); ocr[id] = nil }

    // MARK: Asking

    func ask(_ question: String, in id: UUID) async {
        let store = ConversationStore.shared
        guard let existing = store.conversation(id), !busy.contains(id) else { return }
        let history = existing.messages

        let reply = Message(role: .assistant, text: "")
        store.mutate(id) { c in
            if c.messages.isEmpty { c.title = Self.title(from: question) }
            c.messages.append(Message(role: .user, text: question))
            c.messages.append(reply)
        }
        busy.insert(id)
        statuses[id] = ocr[id] != nil ? "Reading the screen…" : "Thinking…"
        defer { busy.remove(id); statuses[id] = nil; store.mutate(id) { _ in } }

        // Wait for OCR of the screenshot, if it's still running.
        if let task = ocr[id] {
            let text = await task.value
            store.mutate(id, save: false) { if $0.screenText.isEmpty { $0.screenText = text } }
            ocr[id] = nil
        }
        statuses[id] = "Thinking…"
        let screenText = store.conversation(id)?.screenText ?? ""

        if let reason = unavailableReason {
            setReply(reason, id: id, replyID: reply.id)
            return
        }

        var limit = 7000
        for attempt in 0..<2 {
            do {
                let session = LanguageModelSession(
                    instructions: Self.instructions(screenText: String(screenText.prefix(limit)))
                )
                let stream = session.streamResponse(to: Self.prompt(history: history, question: question))
                for try await partial in stream {
                    if !partial.content.isEmpty, statuses[id] != nil { statuses[id] = nil }
                    setReply(partial.content, id: id, replyID: reply.id)
                }
                return
            } catch let error as LanguageModelSession.GenerationError {
                if case .exceededContextWindowSize = error, attempt == 0 {
                    limit = 3000
                    setReply("", id: id, replyID: reply.id)
                    continue
                }
                if case .guardrailViolation = error {
                    setReply("The on-device model declined to answer that.", id: id, replyID: reply.id)
                } else {
                    setReply("Couldn't answer: \(error.localizedDescription)", id: id, replyID: reply.id)
                }
                return
            } catch {
                setReply("Couldn't answer: \(error.localizedDescription)", id: id, replyID: reply.id)
                return
            }
        }
    }

    // MARK: Helpers

    private func setReply(_ text: String, id: UUID, replyID: UUID) {
        ConversationStore.shared.mutate(id, save: false) { c in
            if let i = c.messages.firstIndex(where: { $0.id == replyID }) { c.messages[i].text = text }
        }
    }

    private static func title(from question: String) -> String {
        let line = question.split(whereSeparator: \.isNewline).first.map(String.init) ?? question
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    private static func instructions(screenText: String) -> String {
        let shown = screenText.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        You help the user understand what is on their Mac screen. You can't see the screenshot \
        itself. You are given the text recognized in it, which may be incomplete, out of order, \
        or contain errors. Answer the user's question from that text. Be direct and brief, in \
        plain language, with no greeting or preamble. \(Prefs.shared.answerStyle.instruction) If the \
        text doesn't contain enough to answer, say what is missing instead of guessing.

        Text recognized on screen:
        <<<
        \(shown.isEmpty ? "(no text was recognized)" : shown)
        >>>
        """
    }

    private static func prompt(history: [Message], question: String) -> String {
        let recent = history.suffix(6).filter { !$0.text.isEmpty }
        guard !recent.isEmpty else { return question }
        let lines = recent
            .map { "\($0.role == .user ? "User" : "Assistant"): \($0.text.prefix(600))" }
            .joined(separator: "\n")
        return "Conversation so far:\n\(lines)\n\nNew question: \(question)"
    }
}
