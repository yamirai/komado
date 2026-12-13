// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// What the menu bar icon opens (D-118): the questions waiting for the user, which can be decided
/// here as well; asking for clarification and the samples stay in the main window.
struct MenuPopover: View {
    let account: AccountModel
    @Bindable var inbox: InboxModel
    let settings: SettingsNavigator
    @Environment(\.openWindow) private var openWindow
    /// The question open in the popover, or nil for the list.
    @State private var openID: String?

    private static let listed = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if account.step == .checking {
                ProgressView().frame(maxWidth: .infinity).padding(12)
            } else if account.step != .done {
                signedOut
            } else if let open = inbox.card(for: openID), open.answerableVersion != nil {
                MenuQuestion(inbox: inbox, open: open, back: { self.openID = nil }) {
                    inbox.section = .toYou
                    inbox.selection = open.questionID
                    openWindow.inFront(id: "inbox")
                }
                .id(open.questionID)
            } else {
                list
            }
            Divider()
            footer
        }
        .frame(width: 360)
        .task(id: inbox.listRevision) { await inbox.showStored() }
    }

    private var header: some View {
        HStack {
            if let me = account.me {
                Text(me.displayName ?? "").font(.headline)
                Text(me.handle ?? "").foregroundStyle(.secondary)
            } else {
                Text("komado").font(.headline)
            }
            Spacer()
        }
        .padding(12)
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You are not signed in.")
            Button("Sign in…") { openWindow.inFront(id: "welcome") }
        }
        .padding(12)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if inbox.toYou.isEmpty {
                Label("Nothing for you to decide", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                Text("For you · \(inbox.toYou.count)").font(.caption.bold()).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
                FittingScrollView(maxHeight: 400) {
                    VStack(spacing: 0) {
                        ForEach(inbox.toYou.prefix(Self.listed), id: \.id) { question in
                            Button {
                                openID = question.id
                            } label: {
                                QuestionRow(question: question, showsAsker: true, showsSummary: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(MenuRowStyle())
                        }
                    }
                }
                if inbox.toYou.count > Self.listed {
                    Button("\(inbox.toYou.count - Self.listed) more in komado") { openWindow.inFront(id: "inbox") }
                        .buttonStyle(.link)
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
            RefusalBanner(inbox: inbox, compact: true)
        }
    }

    private var footer: some View {
        HStack {
            if let synced = inbox.lastSyncedAt {
                Text("Synced \(synced.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open komado") { openWindow.inFront(id: "inbox") }
            Menu {
                Button("Settings…") { settings.open(settings.tab) }
                Divider()
                Button("Quit komado") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More")
        }
        .padding(10)
    }
}

private struct MenuRowStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(PopoverFill.of(pressed: configuration.isPressed, hovering: hovering)))
            .padding(.horizontal, 4)
            .onHover { hovering = $0 }
    }
}

/// Hover and press in the popover use the system's neutral fills, which adapt to its translucent
/// material; the warm bg-tertiary token reads as yellow there.
private enum PopoverFill {
    static func of(pressed: Bool, hovering: Bool) -> AnyShapeStyle {
        if pressed { return AnyShapeStyle(.fill.secondary) }
        if hovering { return AnyShapeStyle(.fill.tertiary) }
        return AnyShapeStyle(Color.clear)
    }
}

/// A small button in the popover that shows where it can be clicked when the pointer is over it.
private struct MenuToolStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 4).fill(PopoverFill.of(pressed: configuration.isPressed, hovering: hovering)))
            .onHover { hovering = $0 }
    }
}

/// One question decided in the popover: who asked and its options, a note, and the decision. The
/// option and the note are its own, so a note being written in the main window is kept.
private struct MenuQuestion: View {
    let inbox: InboxModel
    let open: InboxModel.OpenCard
    let back: () -> Void
    let openInKomado: () -> Void
    @State private var chosenOptionID: String?
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: back) { Label("For you", systemImage: "chevron.left") }
                Spacer()
                // The actions on the question are icons, like a toolbar: the popover is too narrow for
                // their labels, which show on hover.
                if let question = open.question {
                    CopyForClaudeButton(inbox: inbox, question: question).labelStyle(.iconOnly)
                }
                Button(action: openInKomado) { Label("Open in komado", systemImage: "macwindow") }
                    .labelStyle(.iconOnly)
                    .help("Open in komado")
            }
            .buttonStyle(MenuToolStyle())
            FittingScrollView(maxHeight: 340) {
                VStack(alignment: .leading, spacing: 8) {
                    if let question = open.question {
                        Text([question.asker.displayName, question.waitingText, question.threadText].joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(open.card.title).font(.headline)
                    Text(open.card.summary).font(.callout).textSelection(.enabled)
                    if hasMaterial {
                        Button {
                            openInKomado()
                        } label: {
                            Label("Samples or supporting material are in komado", systemImage: "rectangle.on.rectangle")
                                .font(.caption)
                        }
                        .buttonStyle(.link)
                    }
                    ForEach(open.card.options ?? [], id: \.id) { option in
                        optionRow(option)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField(open.card.kind.known == .open ? "Your answer" : "Note (optional)", text: $note, axis: .vertical)
                .lineLimit(1...3)
            HStack {
                Spacer()
                Button(AnswerSubmission.buttonLabel(card: open.card, optionID: chosenOptionID)) {
                    guard let answer else { return }
                    Task {
                        await inbox.submit(answer)
                        back()
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(answer == nil)
            }
        }
        .padding(12)
    }

    private var answer: AnswerSubmission? { InboxModel.answer(for: open, optionID: chosenOptionID, note: note) }

    private var hasMaterial: Bool {
        !open.previewPages.isEmpty || !(open.card.evidence ?? []).isEmpty || !(open.card.links ?? []).isEmpty
            || (open.card.options ?? []).contains { $0.image != nil }
    }

    private func optionRow(_ option: Components.Schemas.QuestionOption) -> some View {
        let chosen = chosenOptionID == option.id
        return Button {
            chosenOptionID = option.id
        } label: {
            // The same marks as the main window's option cards: a thicker blue border when chosen.
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(option.id). \(option.label)").font(.callout.weight(.semibold))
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
            .padding(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(chosen ? Color.borderBrand : Color.borderPrimary, lineWidth: chosen ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
