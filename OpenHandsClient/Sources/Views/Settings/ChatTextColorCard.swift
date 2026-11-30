import SwiftUI

struct ChatTextColorCard: View {
    @Binding var selection: ChatTextColor

    var body: some View {
        SectionCard(
            title: "Chat text colour",
            subtitle: "Choose the colour of message text instead of the default."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                    spacing: 8
                ) {
                    ForEach(ChatTextColor.allCases) { option in
                        Button {
                            selection = option
                        } label: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(option.swatch)
                                    .frame(width: 13, height: 13)
                                    .overlay(
                                        Circle().stroke(Theme.strokeStrong, lineWidth: 0.5)
                                    )
                                Text(option.title)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(
                                        selection == option ? Theme.accent : Theme.textSecondary
                                    )
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selection == option ? Theme.accent.opacity(0.12) : Theme.fieldFill)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(
                                                selection == option ? Theme.accent.opacity(0.5) : Theme.stroke,
                                                lineWidth: 1
                                            )
                                    )
                            )
                        }
                        .buttonStyle(PressableStyle())
                    }
                }

                Text(previewLabel)
                    .font(.system(size: 13))
                    .foregroundStyle(selection.isTinted ? selection.textColor : Theme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(selection.bubbleFill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(
                                        selection.isTinted
                                            ? selection.textColor.opacity(0.3)
                                            : Theme.stroke,
                                        lineWidth: 1
                                    )
                            )
                    )
            }
        }
    }

    private var previewLabel: String {
        selection.isTinted ? "This is how your chat text will look." : "Default chat text colour."
    }
}
