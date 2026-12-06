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
            // Three sizes on the card: the title, the body and captions (design: question card).
            Text(card.title).font(.title3.weight(.semibold))
            Text(card.summary).font(.callout).textSelection(.enabled)
            if let constraints = card.constraints, !constraints.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Constraints").font(.callout.weight(.semibold))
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
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, line in
                Text("• \(line)")
            }
        }
        .font(.callout)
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
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        OptionKey(number: number)
                        Text(verbatim: "\(letter). \(option.label)").font(.callout.weight(.semibold))
                        if option.recommended == true {
                            RecommendedBadge()
                        }
                    }
                    Text(option.tradeoff).font(.caption).foregroundStyle(.secondary)
                    if option.recommended == true, let reason = option.recommendReason {
                        Text(reason).font(.caption).foregroundStyle(Color.textBrand)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            // Kept apart from choosing the card, so trying a sample never chooses it (design: OptionCard).
            if option.html != nil {
                Button(isPreviewing ? String(localized: "Showing the sample") : String(localized: "See the sample"), action: tryOut)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .disabled(isPreviewing)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(hovering && !isChosen ? Color.bgTertiary : Color.clear, in: .rect(cornerRadius: 8))
        // The chosen card is told by its thicker blue border, not by a fill (design: OptionCard).
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isChosen ? Color.borderBrand : Color.borderPrimary, lineWidth: isChosen ? 2 : 1)
        )
        .onHover { hovering = $0 }
    }
}

/// The number key that chooses an option, drawn like a key cap (design: OptionCard).
struct OptionKey: View {
    let number: Int

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.borderPrimary))
            .accessibilityLabel("Key \(number)")
    }
}
