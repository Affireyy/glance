import AppKit
import Observation

/// Everything is stored under ~/Library/Application Support/Glance
///   conversations.json
///   Screenshots/<conversation id>.jpg
@MainActor @Observable
final class ConversationStore {
    static let shared = ConversationStore()

    private(set) var conversations: [Conversation] = []

    @ObservationIgnored let folderURL: URL
    @ObservationIgnored private let dataURL: URL
    @ObservationIgnored private let shotsURL: URL
    @ObservationIgnored private let imageCache = NSCache<NSUUID, NSImage>()

    private init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glance", isDirectory: true)
        folderURL = base
        dataURL = base.appendingPathComponent("conversations.json")
        shotsURL = base.appendingPathComponent("Screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: shotsURL, withIntermediateDirectories: true)
        load()
    }

    func conversation(_ id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func insert(_ conversation: Conversation) {
        conversations.insert(conversation, at: 0)
        save()
    }

    func mutate(_ id: UUID, save shouldSave: Bool = true, _ change: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
        if shouldSave { save() }
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        imageCache.removeObject(forKey: id as NSUUID)
        try? FileManager.default.removeItem(at: shotURL(id))
        save()
    }

    func deleteAll() {
        conversations = []
        imageCache.removeAllObjects()
        try? FileManager.default.removeItem(at: shotsURL)
        try? FileManager.default.createDirectory(at: shotsURL, withIntermediateDirectories: true)
        save()
    }

    /// Size of everything Glance has stored. Re-evaluated whenever conversations change.
    var storageBytes: Int {
        _ = conversations.count   // so views showing this update when conversations change
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: folderURL, includingPropertiesForKeys: keys) else { return 0 }
        var total = 0
        for case let url as URL in walker {
            total += (try? url.resourceValues(forKeys: Set(keys)).fileSize) ?? 0
        }
        return total
    }

    // MARK: Screenshots

    private func shotURL(_ id: UUID) -> URL {
        shotsURL.appendingPathComponent("\(id.uuidString).jpg")
    }

    func saveScreenshot(_ image: CGImage, for id: UUID) {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.65]) else { return }
        try? data.write(to: shotURL(id), options: .atomic)
    }

    func screenshot(for id: UUID) -> NSImage? {
        if let cached = imageCache.object(forKey: id as NSUUID) { return cached }
        guard let image = NSImage(contentsOf: shotURL(id)) else { return nil }
        imageCache.setObject(image, forKey: id as NSUUID)
        return image
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: dataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        conversations = (try? decoder.decode([Conversation].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        do {
            try encoder.encode(conversations).write(to: dataURL, options: .atomic)
        } catch {
            print("Glance: failed to save conversations: \(error)")
        }
    }
}
