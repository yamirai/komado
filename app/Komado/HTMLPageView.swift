// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI
import WebKit

/// A one-pager HTML in a web view made for this page alone (spec 7.4): disposable storage, no
/// bridge to the app, no moving away, and no camera, microphone or file access.
struct HTMLPageView: View {
    let page: URL
    let html: Data
    let network: HTMLNetwork
    @State private var pendingLink: LinkDestination?
    @State private var blocked = false

    var body: some View {
        VStack(spacing: 0) {
            // Neutral and quiet, told by its icon and words (design: showing what Claude made).
            HStack {
                Image(systemName: "exclamationmark.shield")
                Text("This page was made by the asker's Claude.")
                Spacer()
                Text(networkLabel)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.bgTertiary, in: .rect(cornerRadius: 8))
            .padding(8)
            if blocked {
                ContentUnavailableView(
                    "The page was not opened",
                    systemImage: "exclamationmark.shield",
                    description: Text("Its network limits could not be set up.")
                )
            } else {
                WebPage(page: page, html: html, network: network, onLink: { pendingLink = $0 }, onBlocked: { blocked = true })
            }
        }
        .confirmsOpening($pendingLink)
    }

    private var networkLabel: String {
        switch network {
        case .any: String(localized: "Network: allowed")
        case .allowlist(let domains): String(localized: "Network: only \(domains.joined(separator: ", "))")
        case .none: String(localized: "Network: blocked")
        }
    }
}

/// The compiled content rules for each network setting; the setting is fixed while the app runs,
/// so pages after the first reuse the list.
@MainActor
private enum ContentRules {
    static var compiled: [String: WKContentRuleList] = [:]

    static func list(for rules: String) async throws -> WKContentRuleList? {
        if let list = compiled[rules] { return list }
        let list = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "komado-html-network",
            encodedContentRuleList: rules
        )
        compiled[rules] = list
        return list
    }
}

private struct WebPage: NSViewRepresentable {
    let page: URL
    let html: Data
    let network: HTMLNetwork
    let onLink: @MainActor (LinkDestination) -> Void
    let onBlocked: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Cookies and storage live only as long as this view.
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: HTMLPagePolicy.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        if let script = HTMLNetworkRules.blockingScript(network) {
            // The third limit, for what is not a URL load: in every frame, before the page's own code.
            configuration.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            )
        }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        let rules = HTMLNetworkRules.contentRules(network)
        Task { @MainActor in
            // The second limit: if the rules cannot be compiled the page is not loaded at all.
            if let rules {
                guard let list = try? await ContentRules.list(for: rules) else { return onBlocked() }
                // The web view copied the configuration when it was made; the rules go on its copy.
                view.configuration.userContentController.add(list)
            }
            view.load(URLRequest(url: page))
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKURLSchemeHandler {
        let parent: WebPage
        /// The first limit, enforced by WebKit for everything the page loads.
        let contentSecurityPolicy: String

        init(_ parent: WebPage) {
            self.parent = parent
            contentSecurityPolicy = HTMLNetworkRules.contentSecurityPolicy(parent.network)
        }

        // Serves the page itself and nothing else from the app scheme.
        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard task.request.url == parent.page else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let response = HTTPURLResponse(
                url: parent.page,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "text/html; charset=utf-8",
                    "Content-Security-Policy": contentSecurityPolicy,
                ]
            )!
            task.didReceive(response)
            task.didReceive(parent.html)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            switch HTMLPagePolicy.navigation(to: url, page: parent.page, isMainFrame: action.targetFrame?.isMainFrame ?? true) {
            case .load:
                decisionHandler(.allow)
            case .askToOpen(let destination):
                decisionHandler(.cancel)
                if action.navigationType == .linkActivated { parent.onLink(destination) }
            case .block:
                decisionHandler(.cancel)
            }
        }

        // Never a new web view: a link the user clicks with target="_blank" is offered to open in the
        // browser, and windows a script opens on its own are refused.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if action.navigationType == .linkActivated, let url = action.request.url,
                let destination = LinkDestination(url: url)
            {
                parent.onLink(destination)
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
