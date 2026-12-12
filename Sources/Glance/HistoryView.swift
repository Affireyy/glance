import SwiftUI
import Observation

@MainActor @Observable
final class Navigation {
    static let shared = Navigation()
    var selection: UUID?
    var query = ""
}

/// Follow-up drafts, kept per conversation (avoids @State, which needs Xcode's macro plugin).
@MainActor @Observable
final class Drafts {
    static let shared = Drafts()
    var text: [UUID: String] = [:]
}

/// Owns the conversations window. While it's open the app also shows in the Dock;
/// closing it returns Glance to being a menu-bar-only app.
@MainActor
final class HistoryWindowController {
    static let shared = HistoryWindowController()
    private var window: NSWindow?

    func show(selecting id: UUID? = nil) {
        if let id { Navigation.shared.selection = id }
        if window == nil { window = makeWindow() }
        _ = NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        let host = NSHostingController(rootView: HistoryView())
        host.sizingOptions = []
        w.contentViewController = host
        w.title = "Glance"
        w.isReleasedWhenClosed = false
        w.center()
        w.setFrameAutosaveName("GlanceHistory")

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: w, queue: .main
        ) { _ in
            MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.accessory) }
        }
        return w
    }
}

struct HistoryView: View {
    private let store = ConversationStore.shared
    @Bindable private var nav = Navigation.shared
    @Bindable private var prefs = Prefs.shared

    private var filtered: [Conversation] {
        let query = nav.query
        guard !query.isEmpty else { return store.conversations }
        return store.conversations.filter { c in
            c.title.localizedCaseInsensitiveContains(query)
                || c.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(filtered, selection: $nav.selection) { conversation in
                ConversationRow(conversation: conversation)
                    .contextMenu {
                        Button("Delete", role: .destructive) { delete(conversation.id) }
                    }
            }
            .animation(Motion.smooth, value: filtered.map(\.id))
            .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 360)
            .searchable(text: $nav.query, placement: .sidebar, prompt: "Search")
            .overlay {
                if store.conversations.isEmpty {
                    Text("No conversations yet")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } detail: {
            if let id = nav.selection, store.conversation(id) != nil {
                ConversationDetail(id: id).id(id)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 34, weight: .light))
                    Text("Press \(prefs.askShortcutValue?.display ?? "your shortcut") anywhere to ask about your screen")
                        .font(.callout)
                }
                .foregroundStyle(.tertiary)
            }
        }
        .frame(minWidth: 780, minHeight: 480)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    CaptureController.shared.toggle()
                } label: {
                    Label("New Capture", systemImage: "plus.viewfinder")
                }
                .help("Ask about the screen \(prefs.askShortcutValue.map { "(\($0.display))" } ?? "")")

                Button {
                    if let id = nav.selection { delete(id) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(nav.selection == nil)

                Button {
                    SettingsWindowController.shared.show()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings")
            }
        }
    }

    private func delete(_ id: UUID) {
        if nav.selection == id { nav.selection = nil }
        withAnimation(Motion.smooth) { store.delete(id) }
    }
}

private let relativeFormatter: RelativeDateTimeFormatter = {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    return f
}()

struct ConversationRow: View {
    let conversation: Conversation

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let image = ConversationStore.shared.screenshot(for: conversation.id) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 46, height: 31)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 2) {
                Text(conversation.title).lineLimit(1)
                Text(relativeFormatter.localizedString(for: conversation.createdAt, relativeTo: .now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ConversationDetail: View {
    let id: UUID
    private let store = ConversationStore.shared
    private let assistant = Assistant.shared

    private var draft: String { Drafts.shared.text[id] ?? "" }
    private var draftBinding: Binding<String> {
        Binding(get: { Drafts.shared.text[id] ?? "" }, set: { Drafts.shared.text[id] = $0 })
    }
    private var busy: Bool { assistant.isBusy(id) }
    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy
    }

    var body: some View {
        if let conversation = store.conversation(id) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if let image = store.screenshot(for: id) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 240, alignment: .leading)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                        }
                        ForEach(conversation.messages) { message in
                            MessageView(
                                message: message,
                                pending: busy && message.id == conversation.messages.last?.id,
                                status: assistant.status(for: id)
                            )
                            .id(message.id)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                    }
                    .animation(Motion.smooth, value: conversation.messages.count)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 720, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: conversation.messages.count) {
                    if let last = conversation.messages.last {
                        withAnimation(Motion.smooth) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationTitle(conversation.title)
            .navigationSubtitle(conversation.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask a follow-up", text: draftBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...5)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "return")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(canSend ? Color.primary : Color.secondary.opacity(0.5))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(!canSend)
            .animation(Motion.quick, value: canSend)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxWidth: 720 - 56)
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func send() {
        guard canSend else { return }
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        Drafts.shared.text[id] = ""
        Task { await assistant.ask(question, in: id) }
    }
}

struct MessageView: View {
    let message: Message
    let pending: Bool
    let status: String?

    var body: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .font(.system(size: 15, weight: .semibold))
                .textSelection(.enabled)
        case .assistant:
            if message.text.isEmpty {
                if pending {
                    HStack(spacing: 8) {
                        ThinkingDots()
                        Text(status ?? "Thinking…").contentTransition(.opacity)
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .animation(Motion.quick, value: status)
                }
            } else {
                Text(Markdown.render(message.text))
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }
        }
    }
}
