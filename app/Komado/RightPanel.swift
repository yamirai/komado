// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoAPI
import KomadoCore
import SwiftUI

/// Supporting material for the open card (spec 7.2, 7.5): evidence in numbered order, then the
/// attached links. The explainer HTML takes the evidence's place once it can be shown (T-047).
struct RightPanel: View {
    let card: Components.Schemas.QuestionCard?
    let assets: AssetLoader

    var body: some View {
        if let card {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let evidence = card.evidence ?? []
                    ForEach(Array(evidence.enumerated()), id: \.offset) { index, item in
                        EvidenceItem(number: index + 1, evidence: item, assets: assets)
                    }
                    if let links = card.links, !links.isEmpty {
                        Text("Links").font(.headline)
                        ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                            LinkCard(link: link)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        } else {
            ContentUnavailableView("No question selected", systemImage: "doc.text")
        }
    }
}

private struct EvidenceItem: View {
    let number: Int
    let evidence: Components.Schemas.Evidence
    let assets: AssetLoader
    @State private var image: NSImage?
    @State private var imageFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(evidence.title)").font(.headline)
            Text(evidence.body).textSelection(.enabled)
            if let image {
                Image(nsImage: image).resizable().scaledToFit().accessibilityLabel(evidence.title)
            } else if imageFailed {
                Text("The image could not be shown.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: evidence.image?.common?.id) {
            guard let asset = evidence.image else { return }
            do {
                image = NSImage(data: try await assets.data(for: asset))
                imageFailed = image == nil
            } catch {
                imageFailed = true
            }
        }
    }
}

private struct LinkCard: View {
    let link: Components.Schemas.AttachedLink
    @State private var confirming = false

    var body: some View {
        let destination = LinkDestination(link)
        Button {
            confirming = true
        } label: {
            HStack(alignment: .top) {
                Image(systemName: icon).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.title)
                    if let note = link.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                    Text(destination?.host ?? String(localized: "This link cannot be opened."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(destination == nil)
        .confirmationDialog("Open this link in your browser?", isPresented: $confirming, presenting: destination) { destination in
            Button("Open \(destination.host)") { NSWorkspace.shared.open(destination.url) }
        } message: { destination in
            Text(destination.url.absoluteString)
        }
    }

    private var icon: String {
        switch link.kind {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .figma: "paintpalette"
        case .doc: "doc.text"
        case .artifact: "shippingbox"
        case .other: "link"
        }
    }
}
