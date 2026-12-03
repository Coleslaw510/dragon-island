import SwiftUI

struct ChatTimelineView: View {
    @ObservedObject var chat: ChatStore
    let emptyMessage: String
    let onRetryHistory: () -> Void
    @Binding var isPinnedToBottom: Bool
    let forceScroll: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ChatBanners(
                        status: chat.conversation.status,
                        retryCount: chat.retryCount,
                        isLive: chat.isLive,
                        errorMessage: chat.errorMessage,
                        onResume: { Task { await chat.resume() } },
                        onRetry: { Task { await chat.reload() } },
                        onDismissError: { chat.errorMessage = nil }
                    )

                    emptyContent

                    ForEach(chat.timeline) { item in
                        row(item).id(item.id)
                    }

                    if chat.isWorking {
                        ThinkingIndicator().id("working")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await chat.reload() }
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: chat.timeline.last?.id) { _, _ in follow(proxy, animated: true) }
            .onChange(of: chat.timeline.count) { _, _ in follow(proxy, animated: true) }
            .onChange(of: chat.isWorking) { _, _ in follow(proxy, animated: true) }
            .onChange(of: chat.isLoading) { _, loading in
                guard !loading else { return }
                follow(proxy, animated: false)
            }
            .onChange(of: forceScroll) { _, _ in follow(proxy, animated: true) }
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        if chat.isLoading && chat.timeline.isEmpty {
            HStack {
                Spacer()
                ProgressView().tint(Theme.accent)
                Spacer()
            }
            .padding(.vertical, 50)
        } else if chat.historyUnavailable && chat.timeline.isEmpty && !chat.isWorking {
            EmptyStateView(
                seed: chat.conversation.id,
                title: "Couldn't load this chat",
                message: "The server sent no history and the sandbox is not reachable. "
                    + "Check the runtime host in Settings, then try again.",
                actionTitle: "Try again",
                action: onRetryHistory
            )
        } else if chat.timeline.isEmpty && !chat.isWorking {
            EmptyStateView(
                seed: chat.conversation.id,
                title: "Say hello",
                message: emptyMessage
            )
        }
    }

    @ViewBuilder
    private func row(_ item: TimelineItem) -> some View {
        switch item {
        case .message(let message):
            MessageBubble(message: message, avatarSeed: chat.conversation.id)
        case .error(let error):
            ErrorBanner(message: error.text)
        }
    }

    /// The thread follows new messages. Two passes because the first can run
    /// before the lazy rows are laid out; without the second the newest bubble
    /// can sit just below the fold.
    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        isPinnedToBottom = true
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }
}
