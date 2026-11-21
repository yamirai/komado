// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoAPI
import KomadoCore
import SwiftUI

/// Supporting material for the open card (spec 7.2, 7.5): the explainer HTML, or if there is none
/// the evidence in numbered order, then the attached links.
struct RightPanel: View {
    let questionID: String?
    let card: Components.Schemas.QuestionCard?
    let assets: AssetLoader
    let network: HTMLNetwork

    var body: some View {
        if let card, let questionID, let explainer = card.explainer {
            VStack(spacing: 0) {
                LoadedHTML(questionID: questionID, asset: explainer, assets: assets, network: network)
                links(card)
            }
        } else if let card {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let evidence = card.evidence ?? []
                    ForEach(Array(evidence.enumerated()), id: \.offset) { index, item in
                        EvidenceItem(number: index + 1, evidence: item, assets: assets)
                    }
                    links(card)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        } else {
            ContentUnavailableView("No question selected", systemImage: "doc.text")
        }
    }

    @ViewBuilder
    private func links(_ card: Components.Schemas.QuestionCard) -> some View {
        if let links = card.links, !links.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Links").font(.headline)
                ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                    LinkCard(link: link)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}

/// An HTML asset fetched and checked against the card, then shown in its own web view.
struct LoadedHTML: View {
    let questionID: String
    let asset: Components.Schemas.AssetRef
    let assets: AssetLoader
    let network: HTMLNetwork
    @State private var html: Data?
    @State private var failed = false

    var body: some View {
        Group {
            if let html {
                HTMLPageView(questionID: questionID, html: html, network: network)
            } else if failed {
                ContentUnavailableView("The page could not be shown", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: asset.common?.id) {
            do { html = try await assets.data(for: asset) } catch { failed = true }
        }
    }
}

/// "Try it out" for an option's HTML sample.
struct TrySample: View {
    let questionID: String
    let option: Components.Schemas.QuestionOption
    let assets: AssetLoader
    let network: HTMLNetwork
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let html = option.html {
                LoadedHTML(questionID: questionID, asset: html, assets: assets, network: network)
            }
            HStack {
                Text(option.label)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(8)
        }
        .frame(minWidth: 720, minHeight: 520)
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
