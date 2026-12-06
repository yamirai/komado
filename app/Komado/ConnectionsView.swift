// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI
import UniformTypeIdentifiers

/// The Connections tab of the Settings window (spec 7.3): requests waiting for the user, the people
/// connected, and adding someone by invite or by ID.
struct ConnectionsSettings: View {
    @Bindable var model: ConnectionsModel
    @State private var adding: Adding?
    @State private var selection: String?
    @State private var filter = ""
    @State private var removing: (connection: Connection, block: Bool)?

    enum Adding: String, Identifiable {
        case invite, read, request
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.pendingInvite != nil {
                HStack {
                    Image(systemName: "person.crop.circle.badge.plus")
                    Text("Connect with the person who made this invite?")
                    Spacer()
                    Button("Cancel") { model.dismissPendingInvite() }
                    Button("Connect") { Task { await model.confirmPendingInvite() } }
                        .keyboardShortcut(.defaultAction)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
            }
            TextField("Search connections", text: $filter)
                .textFieldStyle(.roundedBorder)
            List(selection: $selection) {
                if !incoming.isEmpty {
                    Section("Requests for you") {
                        ForEach(incoming, id: \.id) { connection in
                            HStack {
                                PersonLabel(user: connection.user)
                                Spacer()
                                Button("Decline") { Task { await model.remove(connection) } }
                                Button("Accept") { Task { await model.accept(connection) } }
                                    .buttonStyle(.borderedProminent)
                            }
                            .tag(connection.id)
                        }
                    }
                }
                Section("Connections (\(others.count))") {
                    ForEach(others, id: \.id) { connection in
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
                    Button("Send a request by ID…") { adding = .request }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Add someone")
                Button {
                    if let selected { removing = (selected, false) }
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
                Text(message).font(.caption).foregroundStyle(.red)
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
                Button(removing.block ? String(localized: "Block") : String(localized: "Remove"), role: .destructive) {
                    let target = removing
                    Task { await model.remove(target.connection, block: target.block) }
                }
            }
        } message: {
            if let removing {
                Text(
                    removing.block
                        ? String(localized: "They can no longer send you questions or requests.")
                        : String(localized: "You can connect again later with a new invite.")
                )
            }
        }
    }

    private var matching: [Connection] {
        let text = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return model.connections }
        return model.connections.filter {
            $0.user.displayName.lowercased().contains(text) || $0.user.handle.lowercased().contains(text)
        }
    }

    private var incoming: [Connection] { matching.filter { $0.state == .incoming } }
    /// Favorites first, so pinning someone moves them to the top.
    private var others: [Connection] {
        let rest = matching.filter { $0.state != .incoming }
        return rest.filter(isFavorite) + rest.filter { !isFavorite($0) }
    }

    private func isFavorite(_ connection: Connection) -> Bool {
        model.favoriteIDs.contains(connection.user.userId)
    }
    private var selected: Connection? { model.connections.first { $0.id == selection && $0.state != .incoming } }

    private var removalTitle: String {
        guard let removing else { return "" }
        let name = "\(removing.connection.user.displayName) \(removing.connection.user.handle)"
        return removing.block ? String(localized: "Block \(name)?") : String(localized: "Remove \(name)?")
    }

    @ViewBuilder
    private func row(_ connection: Connection) -> some View {
        HStack {
            PersonLabel(user: connection.user)
            Spacer()
            switch connection.state {
            case .requested:
                Text("Requested").foregroundStyle(.secondary)
                Button("Withdraw") { Task { await model.remove(connection) } }
            case .blocked:
                Text("Blocked").foregroundStyle(.secondary)
                Button("Unblock") { Task { await model.remove(connection) } }
            case .connected, .incoming:
                EmptyView()
            }
            Button {
                model.toggleFavorite(connection)
            } label: {
                Image(systemName: isFavorite(connection) ? "star.fill" : "star")
                    .foregroundStyle(isFavorite(connection) ? Color.yellow : Color.secondary)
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
            if connection.state == .connected {
                Button("Remove…") { removing = (connection, false) }
                Divider()
                Button("Block…") { removing = (connection, true) }
            }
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
    @State private var handle = "@"
    @State private var scanning = false
    @State private var cameraProblem: String?
    @State private var choosingImage = false
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch kind {
            case .invite: invite
            case .read: read
            case .request: request
            }
            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { model.message = nil }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            readInvite(fromImageAt: url)
        }
    }

    private var invite: some View {
        Group {
            Text("Your invite").font(.headline)
            if let invite = model.invite {
                HStack(alignment: .top, spacing: 16) {
                    if let image = model.inviteImage {
                        Image(decorative: image, scale: 2).interpolation(.none)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Show this code to the person, or send them the link.")
                        Text(invite.url.absoluteString).textSelection(.enabled).font(.caption)
                        Text("Valid until \(invite.expiresAt.formatted()). It can be used once.").font(.caption).foregroundStyle(.secondary)
                    }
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
            if scanning {
                Group {
                    if let cameraProblem {
                        Text(cameraProblem)
                    } else {
                        QRCameraView(
                            onRead: { text in
                                scanning = false
                                review(text)
                            },
                            onUnavailable: { cameraProblem = $0 }
                        )
                    }
                }
                .frame(width: 400, height: 300)
            }
            TextField("Invite link", text: $inviteText)
                .onSubmit { review(inviteText) }
            HStack {
                Button("Scan with the camera") {
                    cameraProblem = nil
                    scanning = true
                }
                Button("Read from an image…") { choosingImage = true }
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Next") { review(inviteText) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(inviteText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var request: some View {
        Group {
            Text("Send a request by ID").font(.headline)
            Text("They can accept or decline it. Only people who let others find them by ID can be found.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("ID", text: $handle)
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Send request") {
                    Task {
                        working = true
                        await model.request(handle: handle)
                        working = false
                        if model.message == nil { done() }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(working || handle.count < 2)
            }
        }
    }

    /// A readable invite closes the sheet; the Connections tab then asks to confirm it.
    private func review(_ text: String) {
        model.review(inviteText: text)
        if model.pendingInvite != nil { done() }
    }

    private func readInvite(fromImageAt url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let text = (try? QRCode.read(from: image))?.first
        else {
            model.message = String(localized: "No QR code was found in the image.")
            return
        }
        review(text)
    }
}
