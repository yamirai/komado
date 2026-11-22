// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import Testing

@Test func checksForUpdatesOnlyInAnOfficialBuild() {
    let feed = "https://komado.dev/download/appcast.xml"
    #expect(UpdateFeed.isConfigured(["SUFeedURL": feed, "SUPublicEDKey": "example-public-key"]))
    // A build from source leaves the key empty.
    #expect(!UpdateFeed.isConfigured(["SUFeedURL": feed, "SUPublicEDKey": ""]))
    #expect(!UpdateFeed.isConfigured(["SUFeedURL": feed]))
    #expect(!UpdateFeed.isConfigured(["SUFeedURL": "http://komado.dev/download/appcast.xml", "SUPublicEDKey": "key"]))
}
