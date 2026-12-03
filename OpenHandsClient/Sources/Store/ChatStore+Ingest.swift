import Foundation

extension ChatStore {
    /// Applies a whole network page in one pass: one sort, one rebuild.
    func ingestBatch(_ jsonItems: [[String: Any]]) {
        guard !jsonItems.isEmpty else { return }
        var status = conversation.executionStatus
        var changed = false
        var pendingChanged = false
        var replyTime: Date?

        for json in jsonItems {
            guard let event = RawEvent(json: json) else { continue }
            if !event.isHidden, abs(event.timestamp.timeIntervalSinceNow) < 60 {
                noteSignal()
            }
            if let reported = event.executionStatus { status = reported }
            guard !event.isHidden, events[event.id] == nil else { continue }

            events[event.id] = event
            ordered.append(event)
            needsReorder = true
            changed = true

            if event.isMessage, event.role == "user" {
                pendingChanged = removePending(matching: event.text) || pendingChanged
            }
            if event.isFinishAction || (event.isMessage && event.role == "assistant") {
                status = "finished"
                if replyTime == nil || event.timestamp > (replyTime ?? .distantPast) {
                    replyTime = event.timestamp
                }
            } else if event.source == "user" || event.isAction {
                status = "running"
            }
            if event.timestamp > (lastEventTimestamp ?? .distantPast) {
                lastEventTimestamp = event.timestamp
            }
        }

        // Once the agent answers, a delivered local line has done its job. Drop
        // it only when the server also holds the echo, so a missing echo never
        // makes the user's message vanish.
        if let replyTime {
            let before = pending.count
            pending.removeAll { message in
                guard !message.isPending else { return false }
                let sentAfter = message.sentAfter
                guard replyTime > (sentAfter ?? .distantPast) else { return false }
                return ordered.contains { event in
                    guard event.isMessage, (event.role ?? event.source) == "user" else { return false }
                    guard let sentAfter else { return true }
                    return event.timestamp > sentAfter
                }
            }
            if pending.count != before { pendingChanged = true }
        }

        if status != conversation.executionStatus {
            conversation.executionStatus = status
            changed = true
        }
        if changed || pendingChanged {
            rebuild()
        }
        if changed {
            persistHistory()
        }
    }

    func ingest(_ json: [String: Any]) {
        ingestBatch([json])
    }

    /// Reads events straight from the sandbox runtime. Used when the server
    /// returns no history, which happens on deployments that do not mirror
    /// events into the app server store.
    ///
    /// `full` ignores the cursor. `oldest` reads from the start of the
    /// conversation in time order, which is where the user's own messages are.
    func runtimeEvents(limit: Int, full: Bool = false, oldest: Bool = false) async -> [[String: Any]] {
        guard runtimeFailures < 3,
              let app,
              let key = conversation.sessionApiKey, !key.isEmpty,
              let base = RuntimeURL.resolve(
                  conversation: conversation,
                  serverBase: app.baseURL,
                  override: app.runtimeOverride
              ) else {
            return []
        }
        let since = full || oldest ? nil : lastEventTimestamp
        do {
            let items = try await RuntimeClient.events(
                base: base,
                conversationId: conversation.id,
                sessionKey: key,
                limit: limit,
                since: since,
                recent: !oldest
            )
            runtimeFailures = 0
            return items
        } catch {
            runtimeFailures += 1
            return []
        }
    }

    func rebuild() {
        if needsReorder {
            ordered.sort { lhs, rhs in
                lhs.timestamp == rhs.timestamp ? lhs.id < rhs.id : lhs.timestamp < rhs.timestamp
            }
            needsReorder = false
        }
        let output = ChatTimelineBuilder.build(
            orderedEvents: ordered,
            pending: pending,
            canChat: conversation.status.canChat,
            isExecuting: conversation.isExecuting,
            turnStart: turnStart,
            durations: replyDurations,
            lastSignal: lastSignal
        )
        let items = mergeCached(output.items)
        if items != timeline { timeline = items }
        if output.isWorking != isWorking { isWorking = output.isWorking }
        updateTurn(from: output)
    }

    /// Advances the turn clock. A turn starts when the agent begins work and
    /// ends when it stops, and the gap is stored against the final reply.
    private func updateTurn(from output: ChatTimelineBuilder.Output) {
        if output.isWorking {
            if turnStart == nil {
                let start = output.turnStart ?? lastTurnEnd ?? Date()
                turnStart = start
            }
        } else if let start = turnStart {
            let eventEnd = lastAssistantId().flatMap { id in
                ordered.first(where: { $0.id == id })?.timestamp
            }
            let end = max(eventEnd ?? Date(), start)
            lastTurnEnd = end
            if let id = lastAssistantId() {
                replyDurations[id] = end.timeIntervalSince(start)
            }
            turnStart = nil
            rebuildAfterTurnEnd()
        }
    }

    /// Rebuild once so the measured duration reaches the bubble.
    private func rebuildAfterTurnEnd() {
        let output = ChatTimelineBuilder.build(
            orderedEvents: ordered,
            pending: pending,
            canChat: conversation.status.canChat,
            isExecuting: conversation.isExecuting,
            turnStart: nil,
            durations: replyDurations,
            lastSignal: lastSignal
        )
        let items = mergeCached(output.items)
        if items != timeline { timeline = items }
    }

    private func lastAssistantId() -> String? {
        for event in ordered.reversed() where event.isMessage {
            let role = event.role ?? event.source
            if role != "user" { return event.id }
        }
        return nil
    }

    func markSent(_ placeholder: MessageItem) {
        guard let index = pending.firstIndex(where: { $0.id == placeholder.id }) else { return }
        conversation.executionStatus = "running"
        pending[index] = MessageItem(
            id: placeholder.id,
            role: placeholder.role,
            text: placeholder.text,
            timestamp: placeholder.timestamp,
            isPending: false,
            duration: placeholder.duration,
            anchor: placeholder.anchor,
            sentAfter: placeholder.sentAfter
        )
        rebuild()
        persistHistory()
    }

    @discardableResult
    func removePending(matching text: String?) -> Bool {
        guard let text = text?.trimmed, !text.isEmpty,
              let index = pending.firstIndex(where: { sameTurn($0.text, text) }) else {
            return false
        }
        pending.remove(at: index)
        return true
    }

    /// The server echo often differs by blank lines or a wrapped attachment
    /// list, so match on a normalized prefix.
    private func sameTurn(_ local: String, _ remote: String) -> Bool {
        let left = local.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let right = remote.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right || right.hasPrefix(left) || left.hasPrefix(right) { return true }
        return left.count > 24 && (right.contains(left) || left.contains(right))
    }
}
