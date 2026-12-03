import Foundation

/// History loading. The app server mirrors events on some deployments and none
/// on others, so this reads the server first, then the sandbox runtime, which
/// always holds the conversation. The stored transcript paints the screen
/// meanwhile, so reopening a chat never flashes an empty state.
extension ChatStore {
    func seedFromCache() {
        guard !cachedHistory.isEmpty, timeline.isEmpty else { return }
        timeline = cachedHistory.map { .message($0) }
        noteHistoryUnavailable(false)
    }

    func loadHistory() async {
        guard let app else { return }
        // `reached` means a source answered. A failed read and a new chat look
        // the same on screen, and only the failed read deserves an error line.
        var reached = false
        var items: [[String: Any]] = []
        if let fetched = try? await app.events(conversationId: conversation.id, recent: true) {
            items = fetched
            reached = true
        }
        if !isComplete(items) {
            let before = runtimeFailures
            let head = await runtimeEvents(limit: 200, oldest: true)
            // Skip the tail read when the head already failed, so a blocked
            // runtime costs one timeout instead of two.
            let blocked = head.isEmpty && runtimeFailures > before
            let tail = blocked ? [] : await runtimeEvents(limit: 200, full: true)
            items += head + tail
            if !head.isEmpty || !tail.isEmpty { reached = true }
        }
        if !items.isEmpty { ingestBatch(items) }
        let settled = (conversation.createdAt ?? .distantPast) < Date().addingTimeInterval(-300)
        noteHistoryUnavailable(timeline.isEmpty && !reached && settled)
    }

    /// The on-disk transcript fills what the live read leaves out. A cached
    /// line is skipped when the live page already carries the same role and
    /// text within a short window, so a message is never shown twice.
    func mergeCached(_ items: [TimelineItem]) -> [TimelineItem] {
        guard !cachedHistory.isEmpty else { return items }
        let present = Set(items.compactMap { $0.isRealMessage ? $0.id : nil })
        if cachedHistory.allSatisfy({ present.contains($0.id) }) { return items }

        var fresh: [String: [Date]] = [:]
        for item in items {
            guard item.isRealMessage else { continue }
            guard case .message(let message) = item else { continue }
            fresh[key(role: message.role, text: message.text), default: []]
                .append(message.timestamp ?? .distantPast)
        }
        // Cached rows are server messages, so they sort on one clock. Local
        // rows keep their send anchor and are put back after the merge, so a
        // cached row can never push the user's line below a reply.
        let locals = items.filter { $0.isLocalMessage }
        var merged = items.filter { !$0.isLocalMessage }
        var added = false
        for message in cachedHistory {
            let stamp = message.timestamp ?? .distantPast
            let identity = key(role: message.role, text: message.text)
            let window: TimeInterval = message.role == "user" ? 120 : 15
            let repeated = fresh[identity]?.contains {
                abs($0.timeIntervalSince(stamp)) < window
            } ?? false
            guard !repeated else { continue }
            merged.append(.message(message))
            added = true
        }
        guard added else { return items }
        merged.sort(by: Self.chronological)
        for local in locals {
            ChatTimelineBuilder.place(
                local,
                anchor: local.localAnchor,
                sentAfter: local.localSentAfter,
                in: &merged
            )
        }
        return merged
    }

    private static func chronological(_ lhs: TimelineItem, _ rhs: TimelineItem) -> Bool {
        let left = time(lhs)
        let right = time(rhs)
        if left == right { return lhs.id < rhs.id }
        return left < right
    }

    private static func time(_ item: TimelineItem) -> Date {
        guard case .message(let message) = item else { return .distantPast }
        return message.timestamp ?? .distantPast
    }

    private func key(role: String, text: String) -> String {
        let body = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return role + "\u{1F}" + body
    }

    /// Writes the visible messages to disk so the next open paints them at
    /// once. A poll that changes nothing skips the encode.
    func persistHistory() {
        let messages = timeline.compactMap { item -> MessageItem? in
            guard item.isRealMessage, case .message(let message) = item,
                  !message.id.hasPrefix("pending-") else { return nil }
            return message
        }
        guard !messages.isEmpty, !sameMessages(messages, cachedHistory) else { return }
        cachedHistory = messages
        ChatHistoryStore.save(messages, for: conversation.id)
    }

    private func sameMessages(_ lhs: [MessageItem], _ rhs: [MessageItem]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { $0.id == $1.id && $0.text == $1.text }
    }

    /// A page is complete when it carries both the user's line and a reply. The
    /// app server mirrors the user's message but not the reply, so a
    /// user-only page must still be topped up from the runtime.
    private func isComplete(_ items: [[String: Any]]) -> Bool {
        var user = false
        var reply = false
        for json in items {
            guard let event = RawEvent(json: json) else { continue }
            if event.isMessage {
                if event.role == "user" { user = true } else { reply = true }
            } else if event.humanText != nil {
                reply = true
            }
        }
        return user && reply
    }
}
