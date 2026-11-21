// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI
import WebKit

/// A one-pager HTML in a web view made for this page alone (spec 7.4): disposable storage, no
/// bridge to the app, no moving away, and no camera, microphone or file access.
struct HTMLPageView: View {
    let questionID: String
    let html: Data
    let network: HTMLNetwork
    @State private var pendingLink: LinkDestination?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "exclamationmark.shield")
                Text("This page was made by the asker's Claude.")
                Spacer()
                Text(networkLabel).foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(6)
            .background(.bar)
            WebPage(page: HTMLPagePolicy.pageURL(for: questionID), html: html, network: network) { pendingLink = $0 }
        }
        .confirmationDialog(
            "Open this link in your browser?",
            isPresented: Binding(get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }),
            presenting: pendingLink
        ) { destination in
            Button("Open \(destination.host)") { NSWorkspace.shared.open(destination.url) }
        } message: { destination in
            Text(destination.url.absoluteString)
        }
    }

    private var networkLabel: String {
        switch network {
        case .any: String(localized: "Network: allowed")
        case .allowlist(let domains): String(localized: "Network: only \(domains.joined(separator: ", "))")
        case .none: String(localized: "Network: blocked")
        }
    }
}

private struct WebPage: NSViewRepresentable {
    let page: URL
    let html: Data
    let network: HTMLNetwork
    let onLink: @MainActor (LinkDestination) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(page: page, html: html, network: network, onLink: onLink) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Cookies and storage live only as long as this view.
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: HTMLPagePolicy.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        let rules = HTMLNetworkRules.contentRules(network)
        Task { @MainActor in
            // The second limit: if the rules cannot be compiled the page is not loaded at all.
            if let rules {
                guard
                    let list = try? await WKContentRuleListStore.default().compileContentRuleList(
                        forIdentifier: "komado-html-network",
                        encodedContentRuleList: rules
                    )
                else { return }
                configuration.userContentController.add(list)
            }
            view.load(URLRequest(url: page))
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKURLSchemeHandler {
        let page: URL
        let html: Data
        let network: HTMLNetwork
        let onLink: @MainActor (LinkDestination) -> Void

        init(page: URL, html: Data, network: HTMLNetwork, onLink: @escaping @MainActor (LinkDestination) -> Void) {
            self.page = page
            self.html = html
            self.network = network
            self.onLink = onLink
        }

        // Serves the page itself and nothing else from the app scheme.
        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard task.request.url == page else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let response = HTTPURLResponse(
                url: page,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "text/html; charset=utf-8",
                    // The first limit, enforced by WebKit for everything the page loads.
                    "Content-Security-Policy": HTMLNetworkRules.contentSecurityPolicy(network),
                ]
            )!
            task.didReceive(response)
            task.didReceive(html)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            switch HTMLPagePolicy.navigation(to: url, page: page, isMainFrame: action.targetFrame?.isMainFrame ?? true) {
            case .load:
                decisionHandler(.allow)
            case .askToOpen(let destination):
                decisionHandler(.cancel)
                if action.navigationType == .linkActivated { onLink(destination) }
            case .block:
                decisionHandler(.cancel)
            }
        }

        // target="_blank" and window.open: offered as a link, never a new web view.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if action.navigationType == .linkActivated, let url = action.request.url,
                let destination = LinkDestination(url: url)
            {
                onLink(destination)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.deny)
        }

        func webView(
            _ webView: WKWebView,
            runOpenPanelWith parameters: WKOpenPanelParameters,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor ([URL]?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
