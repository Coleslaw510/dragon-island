import SwiftUI

struct ReasoningEffortCard: View {
    let current: ReasoningEffort?
    let isSaving: Bool
    let onSelect: (ReasoningEffort) -> Void

    var body: some View {
        SectionCard(
            title: "Reasoning effort",
            subtitle: "How much the model thinks before it answers."
        ) {
            VStack(spacing: 8) {
                ForEach(ReasoningEffort.allCases) { option in
                    Button {
                        onSelect(option)
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: option.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(current == option ? Theme.accent : Theme.textTertiary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(option.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            Spacer()
                            if current == option {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.green)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(current == option ? Theme.accent.opacity(0.10) : Theme.fieldFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(
                                            current == option ? Theme.accent.opacity(0.45) : Theme.stroke,
                                            lineWidth: 1
                                        )
                                )
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(isSaving)
                }

                if isSaving {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.accent).scaleEffect(0.8)
                        Text("Saving…")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                    }
                }

                Text("Applies to new turns on reasoning-capable models.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
