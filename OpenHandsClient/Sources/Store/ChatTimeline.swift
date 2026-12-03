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
        // different id. A repeated line is dropped when it has no reply after
        // it, so two echoes of one turn collapse without touching the next turn.
        var seenUser: [(key: String, at: Date, index: Int)] = []

        func isAssistant(_ item: TimelineItem) -> Bool {
            if case .message(let message) = item { return !message.isUser }
            return false
        }

        func append(id: String, role: String, text: String, timestamp: Date?, isPending: Bool) {
            let body = text.trimmed
            guard !body.isEmpty else { return }
            if role == "user" {
                let key = Self.normalized(body)
                let at = timestamp ?? .distantPast
                let echoed = seenUser.contains {
                    $0.key == key && abs($0.at.timeIntervalSince(at)) < 60
                }
                let previous = seenUser.last
                let repeatedTurn = previous?.key == key
                    && !items[(previous?.index ?? 0)...].contains(where: isAssistant)
                if echoed || repeatedTurn { return }
                items.append(.message(MessageItem(
                    id: id,
                    role: role,
                    text: text,
                    timestamp: timestamp,
                    isPending: isPending,
                    duration: durations[id]
                )))
                seenUser.append((key, at, items.count - 1))
                lastReply = nil
            } else {
                if !isPending, body == lastReply { return }
                lastReply = body
                items.append(.message(MessageItem(
                    id: id,
                    role: role,
                    text: text,
                    timestamp: timestamp,
                    isPending: isPending,
                    duration: durations[id]
                )))
            }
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

        // Local lines are placed where they were sent, not by wall clock. The
        // anchor keeps a user bubble above a reply even when the device and
        // server clocks disagree.
        for message in pending {
            let body = Self.normalized(message.text.trimmed)
            guard !body.isEmpty else { continue }
            let at = message.timestamp ?? .distantPast
            if seenUser.contains(where: { $0.key == body && abs($0.at.timeIntervalSince(at)) < 60 }) {
                continue
            }
            place(.message(message), anchor: message.anchor, sentAfter: message.sentAfter, in: &items)
            seenUser.append((body, at, items.count - 1))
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

    /// Inserts a local line where it was sent. The anchor wins; when it is gone
    /// the line goes before the first reply that arrived after it was sent.
    static func place(
        _ item: TimelineItem,
        anchor: String?,
        sentAfter: Date?,
        in items: inout [TimelineItem]
    ) {
        if let anchor, let index = items.firstIndex(where: { $0.id == anchor }) {
            items.insert(item, at: index + 1)
            return
        }
        if let sentAfter,
           let index = items.firstIndex(where: { $0.isAssistantMessage && time(of: $0) > sentAfter }) {
            items.insert(item, at: index)
            return
        }
        items.append(item)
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
