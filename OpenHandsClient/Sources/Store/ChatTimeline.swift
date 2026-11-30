import Foundation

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
        durations: [String: TimeInterval]
    ) -> Output {
        var items: [TimelineItem] = []
        var actionIndex: [String: Int] = [:]

        for event in orderedEvents {
            if event.isMessage, let text = event.text {
                let role = event.role ?? event.source
                items.append(.message(MessageItem(
                    id: event.id,
                    role: role,
                    text: text,
                    timestamp: event.timestamp,
                    isPending: false,
                    duration: durations[event.id]
                )))
                continue
            }

            if let errorText = event.errorText {
                items.append(.error(ErrorItem(id: event.id, text: errorText)))
                continue
            }

            if event.isAction {
                let tool = ToolItem(
                    id: event.id,
                    toolName: event.toolName ?? "Tool",
                    kind: event.toolKind ?? "",
                    detail: event.detail ?? "",
                    output: "",
                    exitCode: nil,
                    failed: false,
                    isObservation: false,
                    timestamp: event.timestamp
                )
                let index = items.count
                items.append(.tool(tool))
                actionIndex[event.id] = index
                if let callId = event.toolCallId {
                    actionIndex["call:\(callId)"] = index
                }
                continue
            }

            if event.isObservation {
                let actionId = event.actionId ?? event.toolCallId
                if let actionId,
                   let index = actionIndex[actionId] ?? actionIndex["call:\(actionId)"],
                   case .tool(var tool) = items[index] {
                    tool.output = event.output ?? ""
                    tool.exitCode = event.exitCode
                    tool.failed = event.failed
                    tool.isObservation = true
                    items[index] = .tool(tool)
                } else {
                    items.append(.tool(ToolItem(
                        id: event.id,
                        toolName: event.toolName ?? "Result",
                        kind: event.toolKind ?? "",
                        detail: "",
                        output: event.output ?? "",
                        exitCode: event.exitCode,
                        failed: event.failed,
                        isObservation: true,
                        timestamp: event.timestamp
                    )))
                }
                continue
            }

        }

        items.append(contentsOf: pending.map { .message($0) })
        let working = working(items: items, pending: pending, canChat: canChat, isExecuting: isExecuting)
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
        isExecuting: Bool
    ) -> Bool {
        guard canChat else { return false }
        if pending.contains(where: { $0.isPending }) { return true }
        guard let last = items.last else { return isExecuting }
        switch last {
        case .message(let message):
            return message.isUser && isExecuting
        case .tool(let tool):
            let name = "\(tool.kind) \(tool.toolName)".lowercased()
            return isExecuting && !name.contains("finish")
        case .error:
            return false
        }
    }
}
