import Foundation

extension ChatStore {
    func connect() {
        guard active else { return }
        guard conversation.status.canChat else {
            isLive = false
            return
        }
        guard let app,
              let key = conversation.sessionApiKey, !key.isEmpty,
              let base = RuntimeURL.resolve(
                conversation: conversation,
                serverBase: app.baseURL,
                override: app.runtimeOverride
              ),
              let socket = RuntimeURL.websocket(
                base: base,
                conversationId: conversation.id,
                sessionKey: key
              ) else {
            isLive = false
            startFallbackPolling()
            scheduleReconnect()
            return
        }

        stream.connect(url: socket, sessionKey: key) { [weak self] json in
            Task { @MainActor in self?.ingest(json) }
        } onStateChange: { [weak self] connected in
            Task { @MainActor in self?.handleState(connected) }
        }
    }

    func handleState(_ connected: Bool) {
        isLive = connected
        if connected {
            reconnectAttempt = 0
            retryCount = 0
            errorMessage = nil
            pollTask?.cancel()
            pollTask = nil
        } else if active {
            // The socket can be blocked while the runtime port is not
            // reachable. Polling keeps replies flowing either way.
            startFallbackPolling()
            scheduleReconnect()
        }
    }

    func scheduleReconnect() {
        guard active, reconnectTask == nil, reconnectAttempt < 8 else { return }
        reconnectAttempt += 1
        if reconnectAttempt >= 3 { retryCount = reconnectAttempt }
        let delay = min(12.0, 2.5 * Double(reconnectAttempt))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self else { return }
            self.reconnectTask = nil
            guard self.active else { return }
            self.connect()
        }
    }

    func startFallbackPolling() {
        guard active, pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.active else { return }
                await self.pollOnce()
                let busy = self.isWorking || self.isSending
                let interval: UInt64 = busy ? 800_000_000 : 3_000_000_000
                try? await Task.sleep(nanoseconds: interval)
            }
        }
    }

    /// Fetches once right away, so a reply after a send shows up quickly.
    /// When the live stream is up, one fetch is enough; the socket delivers
    /// the rest and a disconnect starts the polling loop.
    func pollSoon() {
        if !isLive { startFallbackPolling() }
        Task { await pollOnce() }
    }

    func pollOnce() async {
        guard active, let app, !polling else { return }
        polling = true
        defer { polling = false }

        let since = lastEventTimestamp
        var items: [[String: Any]] = []
        if let fetched = try? await app.events(conversationId: conversation.id, since: since) {
            items = fetched
        } else if let fetched = try? await app.events(conversationId: conversation.id) {
            items = fetched
        }
        // The app server can mirror the user's line without the reply, so an
        // empty page is not the only case that needs the runtime. Read it
        // whenever the newest user line has no reply after it.
        if items.isEmpty || !hasReply(items) {
            items += await runtimeEvents(limit: 120)
        }
        ingestBatch(items)
    }

    /// True when the page has no unanswered user message. A page with only a
    /// reply, or only tool traffic, needs no runtime top-up.
    private func hasReply(_ items: [[String: Any]]) -> Bool {
        var lastUser: Date?
        var lastReply: Date?
        for json in items {
            guard let event = RawEvent(json: json), !event.isHidden else { continue }
            if event.isMessage, event.role == "user" {
                if lastUser == nil || event.timestamp > (lastUser ?? .distantPast) {
                    lastUser = event.timestamp
                }
            } else if event.isMessage || event.humanText != nil {
                if lastReply == nil || event.timestamp > (lastReply ?? .distantPast) {
                    lastReply = event.timestamp
                }
            }
        }
        guard let user = lastUser else { return true }
        guard let reply = lastReply else { return false }
        return reply >= user
    }
}
