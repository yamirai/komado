# Repository-wide rules

These rules apply to every change. The process rules (ledgers, commit messages, the workflow before
writing code, information handling) are in `AGENTS.md` and are not repeated here. The checks CI
already runs (SPDX headers, `spec/generated` freshness, oxlint, oxfmt, the server's typecheck and
tests, `swift test`, `xcodebuild`, the vendored GRDB check) are listed in
`docs/guide/03-local-development.md` ("What CI runs"); run them instead of restating them.

- **R-001** Keep the boundaries between the components: only the app talks to the server, and `komado-mcp` and `komado-hook` reach the app only through its Unix socket and open no network connection. Basis: D-009, `docs/guide/02-architecture.md` ("Three boundaries to keep in mind")
- **R-002** Do not call an AI API from the server or the app; the asker's Claude prepares the question card. Basis: D-008
- **R-003** Treat `spec/main.tsp` as the only source of the API's shapes. Use the generated types on both sides (`@komado/spec/api` on the server, `Components.Schemas` in the app) and do not hand-write a type the contract already defines. Basis: D-038, D-055, D-128, D-044
- **R-004** Never edit generated files by hand (`spec/generated/**`, the Swift client generated into `KomadoAPI` at build time); change `spec/main.tsp` or the generator scripts in `spec/scripts/` and regenerate with `pnpm --dir spec build`. Basis: D-038, `spec/generated/typescript/api.ts`, `app/Sources/KomadoAPI/openapi-generator-config.yaml`
- **R-005** Write comments that explain why: constraints, races, platform limits and the rule a behaviour follows, citing it as `(spec N.N)` or `D-NNN`. Do not describe what the code visibly does. Basis: `server/src/core/routes/sync.ts`, `server/src/core/transitions.ts`, `app/Sources/KomadoCore/Sync/SyncEngine.swift`
- **R-006** Name the asker, the answerer and the ID `asker`, `answerer` and `handle` in code, and take every other name in code from the Code column of `docs/glossary.md`. Basis: D-031, `docs/glossary.md`
- **R-007** When a change alters behaviour that `docs/spec.md` describes, change the spec section in the same commit, together with `docs/spec.ja.md`. Basis: `docs/guide/09-contributing.md` ("Before writing code")
- **R-008** Before adding a dependency, check its license and follow `docs/guide/09-contributing.md` ("Treat everything as public") for `NOTICE` and the third-party license files. Basis: `NOTICE`, `scripts/app-third-party-licenses.sh`, `server/scripts/third-party-licenses.mjs`
- **R-108** In the commit that makes a change users or self-hosting operators notice, add a line for it under `## Unreleased` in `CHANGELOG.md`, in `### App` or `### Server`, following the rules at the top of that file. Basis: D-141, `CHANGELOG.md`
