// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// A question card (spec 7.2): prior decisions (collapsed), title and summary, constraints, then
/// the options side by side at the same size, chosen by click or the number keys.
struct QuestionCardView: View {
    let card: Components.Schemas.QuestionCard
    @Binding var chosenOptionID: String?
    /// The option whose sample is in the preview, if any.
    var previewingOptionID: String? = nil
    let tryOut: (Components.Schemas.QuestionOption) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let prior = card.priorDecisions, !prior.isEmpty {
                DisclosureGroup("Decided so far (\(prior.count))") {
                    lines(prior)
                }
            }
            Text(card.title).font(.title2.bold())
            Text(card.summary).textSelection(.enabled)
            if let constraints = card.constraints, !constraints.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Constraints").font(.headline)
                    lines(constraints)
                }
            }
            if let options = card.options, !options.isEmpty {
                optionCards(options)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(characters: .decimalDigits) { press in
            guard let key = press.characters.first, let option = OptionKeys.option(for: key, in: card.options ?? []) else {
                return .ignored
            }
            chosenOptionID = option.id
            return .handled
        }
    }

    private func lines(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, line in
                Text("• \(line)")
            }
        }
    }

    private func optionCards(_ options: [Components.Schemas.QuestionOption]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                OptionCard(
                    option: option,
                    letter: OptionKeys.letter(at: index),
                    number: index + 1,
                    isChosen: chosenOptionID == option.id,
                    isPreviewing: previewingOptionID == option.id,
                    choose: { chosenOptionID = option.id },
                    tryOut: { tryOut(option) }
                )
            }
        }
    }
}

private struct OptionCard: View {
    let option: Components.Schemas.QuestionOption
    let letter: String
    let number: Int
    let isChosen: Bool
    let isPreviewing: Bool
    let choose: () -> Void
    let tryOut: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: choose) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isChosen ? Color.accentColor : .secondary)
                        Text(verbatim: "\(letter). \(option.label)").font(.headline)
                        Spacer()
                        Text(verbatim: "\(number)").font(.caption.monospaced()).foregroundStyle(.secondary)
                            .accessibilityLabel("Key \(number)")
                    }
                    if option.recommended == true {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Recommended").font(.caption.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(.quaternary))
                            if let reason = option.recommendReason {
                                Text(reason).font(.caption)
                            }
                        }
                    }
                    Text(option.tradeoff).font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            if option.html != nil {
                Button(isPreviewing ? String(localized: "Showing the sample") : String(localized: "See the sample"), action: tryOut)
                    .disabled(isPreviewing)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isChosen ? Color.accentColor.opacity(0.10) : hovering ? Color.primary.opacity(0.04) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isChosen ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isChosen ? 2 : 1)
        )
        .onHover { hovering = $0 }
    }
}
