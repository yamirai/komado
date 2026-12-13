// SPDX-License-Identifier: Apache-2.0
import ImageIO
import KomadoAPI
import KomadoCore
import SwiftUI

/// The preview at the right of the main window (spec 7.2): the asker's explainer page or an
/// option's HTML sample, next to the card and its decision bar, so samples can be compared while
/// deciding. Tabs switch between the pages the card has.
struct PreviewPane: View {
    let open: InboxModel.OpenCard
    @Binding var preview: InboxModel.Preview?
    let assets: AssetLoader
    let network: HTMLNetwork

    var body: some View {
        VStack(spacing: 0) {
            if pages.count > 1 {
                Picker("Page", selection: $preview) {
                    ForEach(pages, id: \.self) { page in
                        Text(title(page)).tag(Optional(page))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(8)
            }
            if let preview, let asset = asset(for: preview) {
                LoadedHTML(page: url(for: preview), asset: asset, assets: assets, network: network)
                    // Every page of every question gets a fresh web view, so nothing loaded or stored
                    // for one question is ever seen by another (spec 7.4).
                    .id("\(open.questionID)/\(String(describing: preview))")
            }
        }
        .inspectorColumnWidth(min: 320, ideal: 440)
    }

    /// The explainer first, then the samples in option order.
    private var pages: [InboxModel.Preview] {
        (open.card.explainer == nil ? [] : [.explainer])
            + (open.card.options ?? []).filter { $0.html != nil }.map { .sample(optionID: $0.id) }
    }

    private func title(_ page: InboxModel.Preview) -> String {
        switch page {
        case .explainer: String(localized: "Explainer")
        case .sample(let optionID): String(localized: "Sample \(optionID)")
        }
    }

    private func asset(for page: InboxModel.Preview) -> Components.Schemas.AssetRef? {
        switch page {
        case .explainer: open.card.explainer
        case .sample(let optionID): open.card.options?.first { $0.id == optionID }?.html
        }
    }

    private func url(for page: InboxModel.Preview) -> URL {
        switch page {
        case .explainer: HTMLPagePolicy.pageURL(question: open.questionID)
        case .sample(let optionID): HTMLPagePolicy.pageURL(question: open.questionID, option: optionID)
        }
    }
}

/// The evidence in numbered order and the attached links, under the card in the center (spec 7.2,
/// 7.5).
struct SupportingMaterial: View {
    let card: Components.Schemas.QuestionCard
    let assets: AssetLoader

    var body: some View {
        let evidence = card.evidence ?? []
        let links = card.links ?? []
        if !evidence.isEmpty || !links.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if !evidence.isEmpty {
                    Text("Supporting material").font(.headline)
                    ForEach(Array(evidence.enumerated()), id: \.offset) { index, item in
                        EvidenceItem(number: index + 1, evidence: item, assets: assets)
                    }
                }
                if !links.isEmpty {
                    Text("Links").font(.headline)
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        LinkCard(link: link)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                Image(decorative: image, scale: 2).resizable().scaledToFit().frame(maxHeight: 320, alignment: .leading).accessibilityLabel(evidence.title)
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
        switch link.kind.known {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .figma: "paintpalette"
        case .doc: "doc.text"
        case .artifact: "shippingbox"
        // A kind added in a later version looks like any other link.
        case .other, nil: "link"
        }
    }
}
