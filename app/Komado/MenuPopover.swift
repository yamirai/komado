// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// What the menu bar icon opens (D-110): the questions waiting for the user, which can be decided
/// here as well; asking for clarification, forwarding and the samples stay in the main window.
struct MenuPopover: View {
    let account: AccountModel
    @Bindable var inbox: InboxModel
    let consultSession: ConsultSessionModel
    let settings: SettingsNavigator
    @Environment(\.openWindow) private var openWindow
    /// The question open in the popover, or nil for the list.
    @State private var openID: String?

    private static let listed = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if account.step != .done {
                signedOut
            } else if let openID, let open = inbox.openCard, open.questionID == openID, open.answerableVersion != nil {
                MenuQuestion(inbox: inbox, open: open, back: { self.openID = nil }) {
                    openWindow.inFront(id: "inbox")
                }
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
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let me = account.me {
                    Text(me.displayName ?? "").font(.headline)
                    Text(me.handle ?? "").foregroundStyle(.secondary)
                    Spacer()
                    AwayToggle(account: account, showsError: false)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                } else {
                    Text("komado").font(.headline)
                    Spacer()
                }
            }
            if let error = account.awayError {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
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
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(inbox.toYou.prefix(Self.listed), id: \.id) { question in
                            Button {
                                inbox.section = .toYou
                                inbox.selection = question.id
                                openID = question.id
                            } label: {
                                QuestionRow(question: question, showsAsker: true, hasDraft: inbox.draftIDs.contains(question.id), showsSummary: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(MenuRowStyle())
                        }
                    }
                }
                .frame(maxHeight: 340)
                if inbox.toYou.count > Self.listed {
                    Button("\(inbox.toYou.count - Self.listed) more in komado") { openWindow.inFront(id: "inbox") }
                        .buttonStyle(.link)
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
            notices
        }
    }

    @ViewBuilder
    private var notices: some View {
        let undoable = inbox.submitted
        if undoable != nil || inbox.incomingRequests > 0 || consultSession.state == .stopped || consultSession.expiresSoon {
            VStack(alignment: .leading, spacing: 6) {
                if let undoable {
                    HStack {
                        Text("\(undoable.label). It is sent in a few seconds.").font(.callout).lineLimit(2)
                        Spacer()
                        Button("Undo") { Task { await inbox.undo() } }
                    }
                }
                if inbox.incomingRequests > 0 {
                    notice("\(inbox.incomingRequests) connection requests", systemImage: "person.crop.circle.badge.plus") {
                        settings.open(.connections)
                    }
                }
                if consultSession.state == .stopped {
                    notice("Consult session stopped: reopen…", systemImage: "eye.slash") { settings.open(.claudeCode) }
                } else if consultSession.expiresSoon {
                    notice("Consult session stops within a day: reopen…", systemImage: "clock") { settings.open(.claudeCode) }
                }
            }
            .padding(12)
        }
    }

    private func notice(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                Button("Claude Code sessions…") { inbox.showSessions() }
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
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(configuration.isPressed || hovering ? Color.primary.opacity(0.08) : .clear))
            .padding(.horizontal, 4)
            .onHover { hovering = $0 }
    }
}

/// One question decided in the popover: who asked and its options, a note, and the decision.
private struct MenuQuestion: View {
    @Bindable var inbox: InboxModel
    let open: InboxModel.OpenCard
    let back: () -> Void
    let openInKomado: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: back) { Label("For you", systemImage: "chevron.left") }
                    .buttonStyle(.borderless)
                Spacer()
                Button("Open in komado", action: openInKomado).buttonStyle(.borderless)
            }
            ScrollView {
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
            .frame(maxHeight: 300)
            TextField(open.card.kind == .open ? "Your answer" : "Note (optional)", text: $inbox.note, axis: .vertical)
                .lineLimit(1...3)
            HStack {
                Spacer()
                Button(inbox.decideLabel(for: open)) {
                    Task {
                        await inbox.decide(open)
                        back()
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!inbox.canDecide)
            }
        }
        .padding(12)
    }

    private var hasMaterial: Bool {
        !open.previewPages.isEmpty || !(open.card.evidence ?? []).isEmpty || !(open.card.links ?? []).isEmpty
            || (open.card.options ?? []).contains { $0.image != nil }
    }

    private func optionRow(_ option: Components.Schemas.QuestionOption) -> some View {
        let chosen = inbox.chosenOptionID == option.id
        return Button {
            inbox.chosenOptionID = option.id
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(verbatim: "\(option.id). \(option.label)").fontWeight(chosen ? .semibold : .regular)
                        if option.recommended == true {
                            RecommendedBadge()
                        }
                    }
                    Text(option.tradeoff).font(.caption).foregroundStyle(.secondary)
                    if option.recommended == true, let reason = option.recommendReason {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(chosen ? Color.accentColor.opacity(0.12) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
