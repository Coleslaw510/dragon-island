import SwiftUI
import UIKit

struct MessageBubble: View {
    let message: MessageItem
    let avatarSeed: String
    @EnvironmentObject private var app: AppStore

    private var textColor: Color {
        let choice = app.chatTextColor
        if choice.isTinted { return choice.textColor }
        return message.isUser ? Color.white : Theme.textPrimary
    }

    private var showsBuildTime: Bool {
        !message.isUser && (message.duration ?? 0) >= 60
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 9) {
            if message.isUser {
                Spacer(minLength: 44)
            } else {
                AvatarImage(seed: avatarSeed, size: 26)
            }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 5) {
                Text(MarkdownStore.shared.attributed(for: message.text))
                    .font(.system(size: 15.5))
                    .foregroundStyle(textColor)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(bubbleBackground)

                HStack(spacing: 4) {
                    if showsBuildTime, let duration = message.duration {
                        Image(systemName: "timer")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("Built in \(duration.buildDurationLabel)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        Text("·")
                            .font(.system(size: 9.5, weight: .bold))
                    } else if message.isPending {
                        Image(systemName: "clock")
                            .font(.system(size: 8, weight: .bold))
                    }
                    Text(message.timestamp?.chatTimestamp ?? "")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                }
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 3)
            }

            if !message.isUser {
                Spacer(minLength: 30)
            }
        }
        .opacity(message.isPending ? 0.65 : 1)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.text
            } label: {
                Label("Copy message", systemImage: "doc.on.doc")
            }
        }
    }

    private var bubbleBackground: some View {
        Group {
            if message.isUser {
                if app.chatTextColor.isTinted {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(app.chatTextColor.bubbleFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(app.chatTextColor.textColor.opacity(0.35), lineWidth: 1)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Theme.userGradient)
                }
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(app.chatTextColor.bubbleFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(
                                app.chatTextColor.isTinted
                                    ? app.chatTextColor.textColor.opacity(0.25)
                                    : Theme.stroke,
                                lineWidth: 1
                            )
                    )
            }
        }
    }
}

/// Parsing markdown on every scroll pass is the main cause of jank in long
/// conversations, so keep a bounded cache of parsed strings.
final class MarkdownStore {
    static let shared = MarkdownStore()

    private var storage: [String: AttributedString] = [:]
    private var order: [String] = []
    private let limit = 240

    func attributed(for text: String) -> AttributedString {
        if let cached = storage[text] { return cached }

        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        let value = (try? AttributedString(markdown: text, options: options))
            ?? AttributedString(text)

        storage[text] = value
        order.append(text)
        if order.count > limit {
            storage[order.removeFirst()] = nil
        }
        return value
    }
}
