import SwiftUI

struct PromptView: View {
    @Bindable var model: PromptModel
    @FocusState private var focused: Bool

    private let store = ConversationStore.shared
    private let assistant = Assistant.shared
    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    private var conversation: Conversation? { store.conversation(model.conversationID) }
    private var question: String? {
        conversation?.messages.last(where: { $0.role == .user })?.text
    }
    private var answer: String {
        conversation?.messages.last(where: { $0.role == .assistant })?.text ?? ""
    }
    private var busy: Bool { assistant.isBusy(model.conversationID) }
    private var showsAnswer: Bool { question != nil && model.notice == nil }

    var body: some View {
        VStack(spacing: 0) {
            inputRow
            if let notice = model.notice {
                VStack(spacing: 0) {
                    Divider().opacity(0.5)
                    noticeRow(notice)
                }
                .transition(.opacity)
            } else if let question {
                VStack(spacing: 0) {
                    Divider().opacity(0.5)
                    answerArea(question: question)
                    footer
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.smooth, value: showsAnswer)
        .animation(Motion.smooth, value: model.notice != nil)
        .frame(width: 640)
        .background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .clipShape(shape)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.onHeight($0) }
        // Entrance: a slight settle from above (the window itself fades in).
        .scaleEffect(model.appeared ? 1 : 0.965, anchor: .top)
        .offset(y: model.appeared ? 0 : -8)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { focused = true }
        .onExitCommand { model.onClose() }
    }

    // MARK: Pieces

    private var inputRow: some View {
        HStack(spacing: 12) {
            thumbnail
                .frame(width: 42, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))

            TextField(question == nil ? "Ask about what's on screen" : "Ask a follow-up",
                      text: $model.text)
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .focused($focused)
                .onSubmit { model.submit() }

            ZStack {
                if busy {
                    ThinkingDots().transition(.opacity)
                } else if !model.text.isEmpty {
                    Image(systemName: "return")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .animation(Motion.quick, value: busy)
            .animation(Motion.quick, value: model.text.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var thumbnail: some View {
        ZStack {
            if let thumb = model.thumbnail {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else if model.notice == nil {
                // Still capturing: a soft pulse so it doesn't look stuck.
                if Motion.reduce {
                    Rectangle().fill(.secondary.opacity(0.3))
                } else {
                    PhaseAnimator([0.18, 0.4]) { opacity in
                        Rectangle().fill(.secondary.opacity(opacity))
                    } animation: { _ in
                        .easeInOut(duration: 0.7)
                    }
                }
            } else {
                Image(systemName: "rectangle.dashed").foregroundStyle(.secondary)
            }
        }
        .animation(Motion.smooth, value: model.thumbnail != nil)
    }

    private func answerArea(question: String) -> some View {
        let status = assistant.status(for: model.conversationID) ?? "Thinking…"
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(question)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if answer.isEmpty {
                    if busy {
                        HStack(spacing: 8) {
                            ThinkingDots()
                            Text(status).contentTransition(.opacity)
                        }
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .animation(Motion.quick, value: status)
                        .transition(.opacity)
                    } else {
                        Text(" ").font(.system(size: 15))
                    }
                } else {
                    Text(Markdown.render(answer))
                        .font(.system(size: 15))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.answerHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(model.answerHeight, 24), 320))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("Open in Window") { model.openInWindow() }
            Button {
                model.copyAnswer(answer)
            } label: {
                HStack(spacing: 4) {
                    if model.copied { Image(systemName: "checkmark").transition(.opacity) }
                    Text(model.copied ? "Copied" : "Copy")
                }
            }
            .disabled(answer.isEmpty)
            Spacer()
            Text("esc to close")
        }
        .buttonStyle(QuietButtonStyle())
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func noticeRow(_ notice: PromptNotice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch notice {
            case .needsScreenRecording:
                Text("Glance needs permission to record your screen. Allow it in System Settings → Privacy & Security → Screen & System Audio Recording, then relaunch Glance.")
                Button("Open System Settings") { model.openScreenRecordingSettings() }
                    .buttonStyle(QuietButtonStyle())
                    .foregroundStyle(Color.accentColor)
            case .message(let text):
                Text(text)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }
}
