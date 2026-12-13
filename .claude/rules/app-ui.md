---
paths:
  - "app/Komado/**"
  - "app/Sources/**"
---

# App: windows, models and text for the user

`docs/guide/06-mac-app.md` ("Strings and languages") explains where the text lives.

- **R-082** Make a window's model a `@MainActor @Observable final class` with `private(set)` state, and pass it to views through their initializers (`@Bindable var model` or `let`). Basis: `app/Komado/AccountModel.swift`, `app/Komado/InboxView.swift`, `app/Komado/KomadoApp.swift`
- **R-083** Move slow work, such as deriving the cache key, off the main actor with `Task.detached`. Basis: `app/Komado/AccountModel.swift`
- **R-084** Localize every string shown to the user: a literal key in `Text` or `Button`, `String(localized:)`, or a `LocalizedStringKey` parameter, with its Japanese translation in `app/Komado/Localizable.xcstrings`. Keys used in `KomadoCore` also live in that catalog. Basis: D-004, `app/Komado/Localizable.xcstrings`, `app/project.yml`
- **R-085** Show a value that must not be translated, such as an ID or a server value, with `Text(verbatim:)`. Basis: `app/Komado/InboxView.swift`, `app/Komado/QuestionCardView.swift`
- **R-086** Show the user a localized message chosen from the problem code, never the server's `detail` text. Basis: `app/Sources/KomadoCore/Answers/AnswerRefusal.swift`, `app/Sources/KomadoCore/SignIn/ServerDiscovery.swift`
- **R-087** Take colors from the named tokens in `DesignColors.swift`. Basis: `app/Komado/DesignColors.swift`
