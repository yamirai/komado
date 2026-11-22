// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI
import UniformTypeIdentifiers

/// Managing connections (spec 7.3).
struct ConnectionsView: View {
    @Bindable var model: ConnectionsModel
    @State private var handle = "@"
    @State private var inviteText = ""
    @State private var scanning = false
    @State private var cameraProblem: String?
    @State private var choosingImage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            invite
            Divider()
            add
            if model.pendingInvite != nil {
                HStack {
                    Text("Connect with the person who made this invite?")
                    Button("Connect") { Task { await model.confirmPendingInvite() } }
                        .keyboardShortcut(.defaultAction)
                    Button("Cancel") { model.dismissPendingInvite() }
                }
            }
            Divider()
            list
            if let message = model.message {
                Text(message).foregroundStyle(.red)
            }
            if let notice = model.notice {
                Text(notice).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 480)
        .task { await model.reload() }
        .task(id: model.syncRevision) { await model.showStored() }
        .sheet(isPresented: $scanning) {
            VStack {
                if let cameraProblem {
                    Text(cameraProblem).frame(width: 400, height: 300)
                } else {
                    QRCameraView(
                        onRead: { text in
                            scanning = false
                            model.review(inviteText: text)
                        },
                        onUnavailable: { cameraProblem = $0 }
                    )
                    .frame(width: 400, height: 300)
                }
                Button("Cancel") { scanning = false }
            }
            .padding()
        }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            readInvite(fromImageAt: url)
        }
    }

    private var invite: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your invite").font(.headline)
            if let invite = model.invite {
                HStack(alignment: .top, spacing: 16) {
                    if let image = model.inviteImage {
                        Image(decorative: image, scale: 2).interpolation(.none)
                    }
                    VStack(alignment: .leading) {
                        Text(invite.url.absoluteString).textSelection(.enabled).font(.caption)
                        Text("Valid until \(invite.expiresAt.formatted()). It can be used once.").font(.caption)
                        Button("Copy link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(invite.url.absoluteString, forType: .string)
                        }
                    }
                }
            } else {
                Button("Create an invite") { Task { await model.createInvite() } }
            }
            // Also offered without an invite on screen: one made earlier may still be out there.
            Button("Turn off all your invites") { Task { await model.revokeInvites() } }
        }
    }

    private var add: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add someone").font(.headline)
            HStack {
                TextField("Invite link", text: $inviteText)
                Button("Connect") { model.review(inviteText: inviteText) }
            }
            HStack {
                Button("Scan with the camera") {
                    cameraProblem = nil
                    scanning = true
                }
                Button("Read from an image…") { choosingImage = true }
            }
            HStack {
                TextField("ID", text: $handle)
                Button("Send request") { Task { await model.request(handle: handle) } }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connections").font(.headline)
            ForEach(model.connections, id: \.id) { connection in
                HStack {
                    Button {
                        model.toggleFavorite(connection)
                    } label: {
                        Image(systemName: model.favoriteIDs.contains(connection.user.userId) ? "star.fill" : "star")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Favorite")
                    Text("\(connection.user.displayName) \(connection.user.handle)")
                    Spacer()
                    actions(for: connection)
                }
            }
        }
    }

    @ViewBuilder
    private func actions(for connection: Connection) -> some View {
        switch connection.state {
        case .incoming:
            Button("Accept") { Task { await model.accept(connection) } }
            Button("Decline") { Task { await model.remove(connection) } }
        case .requested:
            Text("Requested").foregroundStyle(.secondary)
            Button("Withdraw") { Task { await model.remove(connection) } }
        case .connected:
            Menu("More") {
                Button("Remove") { Task { await model.remove(connection) } }
                Button("Block") { Task { await model.remove(connection, block: true) } }
            }
            .fixedSize()
        case .blocked:
            Text("Blocked").foregroundStyle(.secondary)
            Button("Unblock") { Task { await model.remove(connection) } }
        }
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
        model.review(inviteText: text)
    }
}
