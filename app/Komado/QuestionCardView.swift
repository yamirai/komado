// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// A question card (spec 7.2): prior decisions (collapsed), title and summary, constraints, then
/// the options side by side at the same size, chosen by click or the number keys.
struct QuestionCardView: View {
    let card: Components.Schemas.QuestionCard
    @Binding var chosenOptionID: String?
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
                    tryOut: { tryOut(option) }
                )
                .onTapGesture { chosenOptionID = option.id }
            }
        }
    }
}

private struct OptionCard: View {
    let option: Components.Schemas.QuestionOption
    let letter: String
    let number: Int
    let isChosen: Bool
    let tryOut: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(letter).font(.headline)
                Text(option.label).font(.headline)
                Spacer()
                Text("\(number)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    .accessibilityLabel("Key \(number)")
            }
            if option.recommended == true {
                Label("Recommended", systemImage: "star.fill").font(.caption.bold()).foregroundStyle(.tint)
                if let reason = option.recommendReason {
                    Text(reason).font(.caption)
                }
            }
            Text(option.tradeoff).font(.callout).foregroundStyle(.secondary)
            if option.html != nil {
                Button("See the sample", action: tryOut)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isChosen ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isChosen ? 2 : 1)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}
