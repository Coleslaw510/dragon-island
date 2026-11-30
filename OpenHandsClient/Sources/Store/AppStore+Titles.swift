import Foundation

extension AppStore {
    /// The server titles a new conversation from its first message and ignores
    /// the title sent at creation. Re-apply a chosen name and pin it so the
    /// auto-title cannot replace it.
    func keepChosenTitle(
        _ title: String,
        conversationId: String,
        current: Conversation
    ) async -> Conversation {
        let chosen = title.trimmed
        guard !chosen.isEmpty else { return current }
        TitlePinStore.save(chosen, for: conversationId)
        guard current.title?.trimmed != chosen, let client else { return current }
        return (try? await client.renameConversation(id: conversationId, title: chosen)) ?? current
    }

    /// Re-applies a pinned title if the server has drifted from it.
    func restorePinnedTitle(_ conversation: Conversation) async -> Conversation {
        guard let pinned = TitlePinStore.activeTitle(for: conversation.id),
              conversation.title?.trimmed != pinned,
              let client else { return conversation }
        return (try? await client.renameConversation(id: conversation.id, title: pinned)) ?? conversation
    }

    /// Restores every drifted pin in one refresh. Skips archived records,
    /// which cannot be renamed, so a poll never sends a doomed request.
    func restorePinnedTitles(_ items: [Conversation]) async -> [Conversation] {
        var result: [Conversation] = []
        result.reserveCapacity(items.count)
        for item in items {
            guard item.status != .archived, item.status != .unknown else {
                result.append(item)
                continue
            }
            result.append(await restorePinnedTitle(item))
        }
        return result
    }
}
