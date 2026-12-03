import Foundation
import Combine

@MainActor
final class ChatStore: ObservableObject {
    @Published var conversation: Conversation
    @Published var timeline: [TimelineItem] = []
    @Published var pending: [MessageItem] = []
    @Published var isLive = false
    @Published private(set) var isLoading = true
    /// Set when both the app server and the runtime had no history for an old
    /// conversation. The empty state then offers a retry instead of "Say hello".
    @Published private(set) var historyUnavailable = false
    @Published private(set) var isSending = false
    @Published var isWorking = false
    /// Last moment any event arrived, used to spot a stale "running" status.
    @Published var lastSignal = Date.distantPast
    @Published var retryCount = 0
    @Published var errorMessage: String?
    @Published var failedText: String?
    @Published var failedAttachments: [PendingAttachment] = []
    /// The newest stored transcript, shown until fresh history arrives.
    var cachedHistory: [MessageItem]

    /// When the current agent turn started, or nil when idle.
    @Published var turnStart: Date?
    /// When the last agent turn ended, used to measure build time.
    var lastTurnEnd: Date?
    /// Measured duration for each assistant reply, keyed by event id.
    var replyDurations: [String: TimeInterval] = [:]

    weak var app: AppStore?
    let stream = EventStream()

    var events: [String: RawEvent] = [:]
    var ordered: [RawEvent] = []
    var needsReorder = false
    var lastEventTimestamp: Date?
    var runtimeFailures = 0

    var active = false
    var reconnectAttempt = 0
    var reconnectTask: Task<Void, Never>?
    var pollTask: Task<Void, Never>?
    var polling = false

    init(conversation: Conversation) {
        self.conversation = conversation
        self.cachedHistory = ChatHistoryStore.load(conversation.id)
    }

    func start(app: AppStore) {
        guard !active else { return }
        active = true
        self.app = app
        Task { await bootstrap() }
    }

    func stop() {
        active = false
        isLive = false
        stream.stop()
        reconnectTask?.cancel()
        reconnectTask = nil
        pollTask?.cancel()
        pollTask = nil
    }

    func updateConversation(_ updated: Conversation) {
        guard updated != conversation else { return }
        let wasRunning = conversation.status.canChat
        conversation = updated
        rebuild()
        guard updated.status.canChat != wasRunning else { return }
        if updated.status.canChat {
            connect()
        } else {
            stream.stop()
            reconnectTask?.cancel()
            reconnectTask = nil
            pollTask?.cancel()
            pollTask = nil
            isLive = false
        }
    }

    func resume() async {
        guard let app else { return }
        do {
            try await app.resume(conversation)
            conversation.sandboxStatus = "RUNNING"
            if let updated = try? await app.latestConversation(id: conversation.id),
               updated.status == .running {
                conversation = updated
            }
            connect()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pause() async {
        guard let app else { return }
        do {
            try await app.pause(conversation)
            stream.stop()
            reconnectTask?.cancel()
            reconnectTask = nil
            pollTask?.cancel()
            pollTask = nil
            isLive = false
            conversation.sandboxStatus = "PAUSED"
            if let updated = try? await app.latestConversation(id: conversation.id),
               updated.status == .paused {
                conversation = updated
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reload() async {
        guard let app else { return }
        if let updated = try? await app.latestConversation(id: conversation.id) {
            conversation = updated
        }
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        retryCount = 0
        runtimeFailures = 0
        // A pull to refresh is a user action, so give a blocked runtime one try.
        await loadHistory()
        stream.stop()
        isLive = false
        connect()
    }

    private func bootstrap() async {
        isLoading = true
        seedFromCache()
        if let app, let updated = try? await app.latestConversation(id: conversation.id) {
            conversation = updated
        }
        guard active else { return }
        await loadHistory()
        isLoading = false
        connect()
    }

    // MARK: - Helpers for extensions

    func noteSending(_ sending: Bool) {
        isSending = sending
    }

    func noteHistoryUnavailable(_ unavailable: Bool) {
        if historyUnavailable != unavailable { historyUnavailable = unavailable }
    }

    /// Records that the agent is active. Debounced so a burst of streamed
    /// events does not republish the whole chat.
    func noteSignal() {
        let now = Date()
        guard lastSignal == .distantPast || now.timeIntervalSince(lastSignal) > 0.4 else { return }
        lastSignal = now
    }
}
