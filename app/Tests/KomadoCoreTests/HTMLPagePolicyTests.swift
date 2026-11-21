// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func keepsThePageWhereItWasLoaded() throws {
    let page = HTMLPagePolicy.pageURL(question: "qst_1")
    #expect(page.absoluteString == "komado-html://qst_1/index.html")
    #expect(HTMLPagePolicy.pageURL(question: "qst_1", option: "a").absoluteString == "komado-html://qst_1/option/a.html")
    #expect(HTMLPagePolicy.navigation(to: page, page: page, isMainFrame: true) == .load)

    let link = URL(string: "https://example.com/docs")!
    let destination = try #require(LinkDestination(url: link))
    #expect(HTMLPagePolicy.navigation(to: link, page: page, isMainFrame: true) == .askToOpen(destination))

    for blocked in ["file:///etc/passwd", "komado://invite?token=x", "komado-html://qst_2/index.html", "javascript:alert(1)"] {
        #expect(HTMLPagePolicy.navigation(to: URL(string: blocked)!, page: page, isMainFrame: true) == .block)
    }
}

@Test func letsFramesShowWebContentButNotLocalFiles() {
    let page = HTMLPagePolicy.pageURL(question: "qst_1")
    #expect(HTMLPagePolicy.navigation(to: URL(string: "https://www.example.com/embed")!, page: page, isMainFrame: false) == .load)
    #expect(HTMLPagePolicy.navigation(to: URL(string: "about:blank")!, page: page, isMainFrame: false) == .load)
    #expect(HTMLPagePolicy.navigation(to: URL(string: "file:///Users")!, page: page, isMainFrame: false) == .block)
    #expect(HTMLPagePolicy.navigation(to: URL(string: "komado-html://qst_2/index.html")!, page: page, isMainFrame: false) == .block)
}

@Test func followsAnchorsWithinThePage() {
    let page = HTMLPagePolicy.pageURL(question: "qst_1")
    let anchor = URL(string: "komado-html://qst_1/index.html#details")!
    #expect(HTMLPagePolicy.navigation(to: anchor, page: page, isMainFrame: true) == .load)
}
