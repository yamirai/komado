// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The Connections tab of the Settings window (spec 7.3): the people connected, and adding someone
/// by invite link.
struct ConnectionsSettings: View {
    @Bindable var model: ConnectionsModel
    @State private var adding: Adding?
    @State private var selection: String?
    @State private var filter = ""
    @State private var removing: Connection?

    enum Adding: String, Identifiable {
        case invite, read
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let inviter = model.pendingInviter {
                HStack {
                    Image(systemName: "person.crop.circle.badge.plus")
                    switch inviter {
                    case .loading:
                        ProgressView().controlSize(.small)
                        Text("Checking the invite…")
                    case .found(let user):
                        Text("Connect with \(user.displayName) (\(user.handle))?")
                    case .unavailable(let reason):
                        Text(reason).foregroundStyle(Color.textError)
                    }
                    Spacer()
                    Button("Cancel") { model.dismissPendingInvite() }
                    if case .found = inviter {
                        Button("Connect") { Task { await model.confirmPendingInvite() } }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.bgTertiary))
            }
            TextField("Search connections", text: $filter)
                .textFieldStyle(.roundedBorder)
            List(selection: $selection) {
                Section("Connections (\(shown.count))") {
                    ForEach(shown, id: \.id) { connection in
                        row(connection).tag(connection.id)
                    }
                }
            }
            .overlay {
                if model.connections.isEmpty {
                    ContentUnavailableView {
                        Label("You are not connected with anyone yet", systemImage: "person.2")
                    } actions: {
                        Button("Create an invite link…") { adding = .invite }
                    }
                }
            }
            HStack(spacing: 4) {
                Menu {
                    Button("Create an invite link…") { adding = .invite }
                    Button("Read an invite…") { adding = .read }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Add someone")
                Button {
                    if let selected { removing = selected }
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(selected == nil)
                .accessibilityLabel("Remove")
                Spacer()
                // Also offered without an invite on screen: one made earlier may still be out there.
                Button("Turn off all your invites") { Task { await model.revokeInvites() } }
            }
            if adding == nil, let message = model.message {
                Text(message).font(.caption).foregroundStyle(Color.textError)
            }
            if let notice = model.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(minHeight: 380)
        .task { await model.reload() }
        .task(id: model.syncRevision) { await model.showStored() }
        .sheet(item: $adding) { kind in
            AddConnectionSheet(model: model, kind: kind) { adding = nil }
        }
        .confirmationDialog(
            removalTitle,
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            if let removing {
                Button("Remove", role: .destructive) {
                    Task { await model.remove(removing) }
                }
            }
        } message: {
            Text("You can connect again later with a new invite.")
        }
    }

    private var matching: [Connection] {
        let text = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return model.connections }
        return model.connections.filter {
            $0.user.displayName.lowercased().contains(text) || $0.user.handle.lowercased().contains(text)
        }
    }

    /// Favorites first, so pinning someone moves them to the top.
    private var shown: [Connection] {
        matching.filter(isFavorite) + matching.filter { !isFavorite($0) }
    }

    private func isFavorite(_ connection: Connection) -> Bool {
        model.favoriteIDs.contains(connection.user.userId)
    }
    private var selected: Connection? { model.connections.first { $0.id == selection } }

    private var removalTitle: String {
        guard let removing else { return "" }
        let name = "\(removing.user.displayName) \(removing.user.handle)"
        return String(localized: "Remove \(name)?")
    }

    @ViewBuilder
    private func row(_ connection: Connection) -> some View {
        HStack {
            PersonLabel(user: connection.user)
            Spacer()
            Button {
                model.toggleFavorite(connection)
            } label: {
                Image(systemName: isFavorite(connection) ? "star.fill" : "star")
                    .foregroundStyle(isFavorite(connection) ? Color.primary : Color.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(isFavorite(connection) ? String(localized: "Remove from favorites") : String(localized: "Add to favorites"))
            .accessibilityLabel("Favorite")
            .accessibilityAddTraits(isFavorite(connection) ? .isSelected : [])
        }
        .contextMenu {
            Button(isFavorite(connection) ? String(localized: "Remove from favorites") : String(localized: "Add to favorites")) {
                model.toggleFavorite(connection)
            }
            Button("Remove…") { removing = connection }
        }
    }
}

private struct PersonLabel: View {
    let user: Components.Schemas.UserSummary

    var body: some View {
        HStack(spacing: 4) {
            Text(user.displayName)
            Text(user.handle).foregroundStyle(.secondary)
        }
    }
}

/// One way of adding someone, in a sheet of its own.
private struct AddConnectionSheet: View {
    @Bindable var model: ConnectionsModel
    let kind: ConnectionsSettings.Adding
    let done: () -> Void
    @State private var inviteText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch kind {
            case .invite: invite
            case .read: read
            }
            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(Color.textError).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { model.message = nil }
    }

    private var invite: some View {
        Group {
            Text("Your invite").font(.headline)
            if let invite = model.invite {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Send this link to the person.")
                    Text(invite.url.absoluteString).textSelection(.enabled).font(.caption)
                    Text("Valid until \(invite.expiresAt.formatted()). It can be used once.").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Copy link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(invite.url.absoluteString, forType: .string)
                    }
                    Spacer()
                    Button("Done", action: done).keyboardShortcut(.defaultAction)
                }
            } else {
                ProgressView()
                HStack {
                    Spacer()
                    Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                }
            }
        }
        .task { if model.invite == nil { await model.createInvite() } }
    }

    private var read: some View {
        Group {
            Text("Read an invite").font(.headline)
            TextField("Invite link", text: $inviteText)
                .onSubmit { review(inviteText) }
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Next") { review(inviteText) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(inviteText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    /// A readable invite closes the sheet; the Connections tab then asks to confirm it.
    private func review(_ text: String) {
        model.review(inviteText: text)
        if model.pendingInvite != nil { done() }
    }
}
