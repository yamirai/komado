// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What a one-pager HTML may do in its web view (spec 7.4). The page is served from an app-only
/// scheme, stays where it was loaded, and hands web links to the user to open in the browser.
public enum HTMLPagePolicy {
    public static let scheme = "komado-html"

    /// The address a page is served at: the question's explainer, or one option's sample.
    public static func pageURL(question questionID: String, option optionID: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = questionID
        components.path = optionID.map { "/option/\($0).html" } ?? "/index.html"
        return components.url!
    }

    public enum Navigation: Equatable, Sendable {
        case load
        case askToOpen(LinkDestination)
        case block
    }

    /// The decision for a navigation in the main frame or in a frame inside the page.
    public static func navigation(to url: URL, page: URL, isMainFrame: Bool) -> Navigation {
        // Anchors within the page (#section) stay on the page.
        if url.withoutFragment == page { return .load }
        if isMainFrame {
            // The page never moves; a web link is offered to the user instead.
            return LinkDestination(url: url).map(Navigation.askToOpen) ?? .block
        }
        // Frames may show web content (subject to the network setting) but never local files,
        // other app schemes or other pages of this one.
        switch url.scheme?.lowercased() {
        case "https", "http", "about", "data": return .load
        default: return .block
        }
    }
}

extension URL {
    var withoutFragment: URL {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false), components.fragment != nil else {
            return self
        }
        components.fragment = nil
        return components.url ?? self
    }
}
