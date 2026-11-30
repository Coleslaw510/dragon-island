import Foundation

/// Remembers the title a person chose when they created a conversation.
///
/// The server renames a conversation from its first message, which overwrites
/// a chosen name. A pin is the app's record of "keep this name", and it is
/// re-applied while the conversation is new. The pin expires after a short
/// window so a later rename from another client is not fought forever.
enum TitlePinStore {
    private static let prefix = "slawbot.titlePin."
    private static let window: TimeInterval = 60 * 60

    struct Pin {
        let title: String
        let savedAt: Date
    }

    static func save(_ title: String, for conversationId: String) {
        let trimmed = title.trimmed
        guard !trimmed.isEmpty else { return }
        UserDefaults.standard.set(
            ["title": trimmed, "savedAt": Date().timeIntervalSince1970],
            forKey: key(for: conversationId)
        )
    }

    static func pin(for conversationId: String) -> Pin? {
        guard let raw = UserDefaults.standard.dictionary(forKey: key(for: conversationId)),
              let title = raw["title"] as? String,
              let stamp = raw["savedAt"] as? Double else { return nil }
        return Pin(title: title, savedAt: Date(timeIntervalSince1970: stamp))
    }

    /// The pinned title, but only while the pin is still fresh.
    static func activeTitle(for conversationId: String) -> String? {
        guard let pin = pin(for: conversationId),
              Date().timeIntervalSince(pin.savedAt) < window else { return nil }
        return pin.title
    }

    static func clear(for conversationId: String) {
        UserDefaults.standard.removeObject(forKey: key(for: conversationId))
    }

    private static func key(for conversationId: String) -> String {
        prefix + conversationId
    }
}
