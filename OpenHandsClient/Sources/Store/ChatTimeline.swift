import Foundation

/// Builds the transcript. Only conversation messages are kept. Tool calls stay
/// off the thread entirely; the "Working" row is the one status line, so the
/// chat reads like a normal message thread.
enum ChatTimelineBuilder {
    struct Output {
        let items: [TimelineItem]
        let isWorking: Bool
        let turnStart: Date?
    }

    static func build(
        orderedEvents: [RawEvent],
        pending: [MessageItem],
        canChat: Bool,
        isExecuting: Bool,
        turnStart: Date?,
        durations: [String: TimeInterval],
        lastSignal: Date = .distantPast,
        now: Date = Date()
    ) -> Output {
        var items: [TimelineItem] = []
        var lastReply: String?
        // The server and the runtime socket each echo the user's line with a
        // different id, so the second copy used to land after the reply. Drop a
        // user line only when it repeats an earlier one within a few seconds.
        var seenUser: [(key: String, at: Date)] = []

        func append(id: String, role: String, text: String, timestamp: Date?, isPending: Bool) {
            let body = text.trimmed
            guard !body.isEmpty else { return }
            if role == "user" {
                let key = Self.normalized(body)
                let at = timestamp ?? .distantPast
                if seenUser.contains(where: { $0.key == key && abs($0.at.timeIntervalSince(at)) < 5 }) {
                    return
                }
                seenUser.append((key, at))
                lastReply = nil
            } else {
                if !isPending, body == lastReply { return }
                lastReply = body
            }
            items.append(.message(MessageItem(
                id: id,
                role: role,
                text: text,
                timestamp: timestamp,
                isPending: isPending,
                duration: durations[id]
            )))
        }

        for event in orderedEvents {
            if event.isMessage, let text = event.text {
                append(
                    id: event.id,
                    role: event.role ?? event.source,
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false
                )
                continue
            }
            // A finish or message action is a chat reply, not machine work.
            if event.isAction, let text = event.humanText {
                append(
                    id: "action-\(event.id)",
                    role: "assistant",
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false
                )
            }
        }

        for message in pending {
            append(
                id: message.id,
                role: message.role,
                text: message.text,
                timestamp: message.timestamp,
                isPending: message.isPending
            )
        }

        items.sort { lhs, rhs in
            let left = time(of: lhs)
            let right = time(of: rhs)
            if left != right { return left < right }
            return lhs.id < rhs.id
        }

        let working = working(
            items: items,
            pending: pending,
            canChat: canChat,
            isExecuting: isExecuting,
            lastSignal: lastSignal,
            now: now
        )
        let start = currentTurnStart(items: items, pending: pending, canChat: canChat)
        return Output(items: items, isWorking: working, turnStart: start)
    }

    /// The moment the latest user message was sent, if the agent is still
    /// working on it. This is the start of the current turn.
    private static func currentTurnStart(
        items: [TimelineItem],
        pending: [MessageItem],
        canChat: Bool
    ) -> Date? {
        guard canChat else { return nil }
        if let pendingUser = pending.last(where: { $0.isUser }) {
            return pendingUser.timestamp
        }
        guard case .message(let last)? = items.last, last.isUser else { return nil }
        return last.timestamp
    }

    private static func working(
        items: [TimelineItem],
        pending: [MessageItem],
        canChat: Bool,
        isExecuting: Bool,
        lastSignal: Date,
        now: Date
    ) -> Bool {
        guard canChat else { return false }
        if pending.contains(where: { $0.isPending }) { return true }
        guard isExecuting else { return false }
        // A status stuck on "running" in an old chat must not pulse forever.
        let newestMessage = items.compactMap { time(of: $0) }.max() ?? .distantPast
        let newest = max(newestMessage, lastSignal)
        if newest > .distantPast, now.timeIntervalSince(newest) > 900 { return false }
        return true
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func time(of item: TimelineItem) -> Date {
        guard case .message(let message) = item else { return .distantPast }
        return message.timestamp ?? .distantPast
    }
}
