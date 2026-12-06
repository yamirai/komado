// SPDX-License-Identifier: Apache-2.0
import ImageIO
import KomadoAPI
import KomadoCore
import SwiftUI

/// Supporting material for the open card (spec 7.2, 7.5): the explainer HTML, or if there is none
/// the evidence in numbered order, then the attached links.
struct RightPanel: View {
    let open: InboxModel.OpenCard?
    let assets: AssetLoader
    let network: HTMLNetwork

    var body: some View {
        if let open, let explainer = open.card.explainer {
            VStack(spacing: 0) {
                LoadedHTML(page: HTMLPagePolicy.pageURL(question: open.questionID), asset: explainer, assets: assets, network: network)
                links(open.card)
            }
            // Another question gets fresh views, so nothing loaded or pending for the last one shows.
            .id(open.questionID)
        } else if let open {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array((open.card.evidence ?? []).enumerated()), id: \.offset) { index, item in
                        EvidenceItem(number: index + 1, evidence: item, assets: assets)
                    }
                    links(open.card)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .id(open.questionID)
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
    let page: URL
    let asset: Components.Schemas.AssetRef
    let assets: AssetLoader
    let network: HTMLNetwork
    @State private var html: Result<Data, any Error>?

    var body: some View {
        Group {
            switch html {
            case .success(let data): HTMLPageView(page: page, html: data, network: network)
            case .failure: ContentUnavailableView("The page could not be shown", systemImage: "exclamationmark.triangle")
            case nil: ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: page) {
            do { html = .success(try await assets.data(for: asset)) } catch { html = .failure(error) }
        }
    }
}

/// "See the sample" for an option's HTML sample.
struct TrySample: View {
    let sample: InboxModel.Sample
    let assets: AssetLoader
    let network: HTMLNetwork
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let html = sample.option.html {
                LoadedHTML(
                    page: HTMLPagePolicy.pageURL(question: sample.questionID, option: sample.option.id),
                    asset: html,
                    assets: assets,
                    network: network
                )
            }
            HStack {
                Text(sample.option.label)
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
    @State private var image: Result<CGImage, any Error>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(evidence.title)").font(.headline)
            Text(evidence.body).textSelection(.enabled)
            switch image {
            case .success(let image):
                Image(decorative: image, scale: 2).resizable().scaledToFit().accessibilityLabel(evidence.title)
            case .failure:
                Text("The image could not be shown.").font(.caption).foregroundStyle(.secondary)
            case nil:
                EmptyView()
            }
        }
        .task(id: evidence.image?.common?.id) {
            guard let asset = evidence.image else { return }
            do {
                image = .success(try await Self.thumbnail(of: assets.data(for: asset)))
            } catch {
                image = .failure(error)
            }
        }
    }

    struct Undecodable: Error {}

    /// Decoded off the main thread and scaled to the panel, so a large screenshot does not stall
    /// the window or stay in memory at full size.
    @concurrent
    nonisolated static func thumbnail(of data: Data) async throws -> CGImage {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { throw Undecodable() }
        return image
    }
}

private struct LinkCard: View {
    let link: Components.Schemas.AttachedLink
    @State private var pending: LinkDestination?

    var body: some View {
        let destination = LinkDestination(link)
        Button {
            pending = destination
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
        .confirmsOpening($pending)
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
