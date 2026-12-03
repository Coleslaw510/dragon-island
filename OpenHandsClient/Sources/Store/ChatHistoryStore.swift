import Foundation

/// Keeps the newest conversation messages on disk, so reopening a chat shows
/// its history even when the app server returns no events. Only messages are
/// stored, never tool calls or state updates.
enum ChatHistoryStore {
    private static let prefix = "slawbot.history."
    private static let messageLimit = 400
    private static let conversationLimit = 40

    static func load(_ conversationId: String) -> [MessageItem] {
        guard let data = UserDefaults.standard.data(forKey: key(conversationId)),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        // Drop local-only bubbles saved by older builds; the server echoes the
        // real copy and a stale local id would show the line twice.
        return entries.map { $0.message }.filter { !$0.id.hasPrefix("pending-") }
    }

    static func save(_ messages: [MessageItem], for conversationId: String) {
        let entries = messages
            .filter { !$0.isPending && !$0.text.trimmed.isEmpty }
            .suffix(messageLimit)
            .map { Entry($0) }
        guard let data = try? JSONEncoder().encode(Array(entries)) else { return }
        UserDefaults.standard.set(data, forKey: key(conversationId))
        touch(conversationId)
    }

    static func forget(_ conversationId: String) {
        UserDefaults.standard.removeObject(forKey: key(conversationId))
    }

    private static func touch(_ conversationId: String) {
        let defaults = UserDefaults.standard
        var order = defaults.stringArray(forKey: orderKey) ?? []
        order.removeAll { $0 == conversationId }
        order.append(conversationId)
        while order.count > conversationLimit {
            forget(order.removeFirst())
        }
        defaults.set(order, forKey: orderKey)
    }

    private static func key(_ conversationId: String) -> String {
        prefix + conversationId
    }

    private static let orderKey = "slawbot.historyOrder"

    private struct Entry: Codable {
        let id: String
        let role: String
        let text: String
        let timestamp: Date?

        init(_ message: MessageItem) {
            id = message.id
            role = message.role
            text = message.text
            timestamp = message.timestamp
        }

        var message: MessageItem {
            MessageItem(
                id: id,
                role: role,
                text: text,
                timestamp: timestamp,
                isPending: false
            )
        }
    }
}
