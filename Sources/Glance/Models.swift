import Foundation

struct Message: Codable, Identifiable, Hashable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
    var date = Date()
}

struct Conversation: Codable, Identifiable, Hashable {
    var id = UUID()
    var createdAt = Date()
    var title = "New conversation"
    /// Text recognized in the screenshot; this is what the model actually reads.
    var screenText = ""
    var messages: [Message] = []
}

enum Markdown {
    static func render(_ string: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: string, options: options)) ?? AttributedString(string)
    }
}
