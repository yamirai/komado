---
paths:
  - "app/Tests/**"
---

# App: tests

`docs/guide/06-mac-app.md` ("Tests") explains the test targets.

- **R-095** Write tests with Swift Testing: free `@Test func` functions named as a sentence about the behaviour, with `#expect` and `#require`; do not use XCTest. Basis: D-043, `app/Tests/KomadoCoreTests/SyncEngineTests.swift`
- **R-096** Test through the public API only, without `@testable import`. Basis: `app/Tests`
- **R-097** Answer API calls with `MockTransport` and build data with the fixtures in `Tests/KomadoCoreTests/Support`; write JSON fixtures inline. Basis: `app/Tests/KomadoCoreTests/Support/MockTransport.swift`, `app/Tests/KomadoCoreTests/Support/Fixtures.swift`
- **R-098** Give a test that touches files a unique temporary directory, and never the real `~/.komado` or `~/.claude`. Basis: `app/Tests/KomadoCacheTests/SQLCipherLocalStoreTests.swift`, `docs/guide/03-local-development.md`
