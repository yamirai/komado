# 7. The API contract

[Guide index](./README.md) · Previous: [6. Inside the Mac app](./06-mac-app.md) · Next: [8. Running your own server](./08-self-hosting.md)

This chapter answers: where the API is defined, what is generated from it, how the server and the
app use the generated code, and the steps for changing an endpoint or a schema.

## One source, four outputs

```mermaid
flowchart LR
  tsp["spec/main.tsp<br/>(TypeSpec)"]
  oa["generated/openapi.yaml"]
  js["generated/json-schema/*.json"]
  ts["generated/typescript/api.ts"]
  val["generated/validators/"]
  server["server: types and<br/>request validation"]
  app["app: KomadoAPI<br/>client and types"]
  tsp --> oa
  tsp --> js
  oa --> ts
  js --> val
  ts --> server
  val --> server
  oa --> app
```

- [`spec/main.tsp`](../../spec/main.tsp) is the only place the API is written (D-002).
- `pnpm --dir spec build` ([`spec/package.json`](../../spec/package.json)) compiles it to OpenAPI
  3.1 and JSON Schema, writes the component schemas as TypeScript types
  ([`spec/scripts/build-types.mjs`](../../spec/scripts/build-types.mjs), D-128), and builds standalone
  validators with Ajv ([`spec/scripts/build-validators.mjs`](../../spec/scripts/build-validators.mjs)).
  The types are written as text, so the build needs no TypeScript compiler API and the repository
  uses TypeScript 7 only; a schema keyword the script does not know stops the build. The validators
  are compiled ahead of time because Workers forbid generating code at run time. Both are built
  from the schemas with their open values closed
  ([`spec/scripts/close-schemas.mjs`](../../spec/scripts/close-schemas.mjs), D-129), so the server
  accepts and sends only the values it knows.
- Everything in `spec/generated` is committed.

## How each side uses it

| Side | Uses | How |
| --- | --- | --- |
| Server | `@komado/spec/api` (types) and `@komado/spec/validators` | Route handlers are typed against the generated types; `readBody` validates every request body |
| App | `spec/generated/openapi.yaml` | `app/Sources/KomadoAPI/openapi.yaml` is a symbolic link to it; the swift-openapi-generator plugin generates the client and types at build time |

Because both sides are generated from the same file, a change that breaks one side breaks its
build: the server's typecheck or the app's `swift test`.

## The rules the API follows

- **Versioned paths.** Everything is under `/v1`. `GET /.well-known/komado` lists the supported
  versions, newest first; the previous version stays usable when a new one arrives (D-020). The
  app refuses a server that does not list `v1`. A feature added after v1.0 gets a name in
  `features`, and the app uses it only with a server that lists it (D-132).
- **Errors** are `application/problem+json` (RFC 9457) with a `code` the app can switch on, such
  as `already_decided`, `recipient_not_connected` or `rate_limited`. `ProblemCode` in
  [`spec/main.tsp`](../../spec/main.tsp) lists them all (D-130), and the server's `ProblemError`
  takes only a listed code, so a new code fails the server's typecheck until it is added there.
- **Open values.** Enumerated values, such as a card's `kind` or a question's `state`, and the
  kinds of files and `/sync` events are open (D-129): a later version of v1 may add one. The app
  reads them through `OpenValue` in
  [`app/Sources/KomadoAPI/OpenValue.swift`](../../app/Sources/KomadoAPI/OpenValue.swift), whose
  `known` is nil for a value it does not know, and skips or shows such values instead of failing.
- **Cards and answers** follow the shapes in spec 5. Some rules span several fields (for example,
  only one option may be recommended); the server checks those in code and answers 422
  `invalid_card` or `invalid_answer`.
- **IDs** are opaque strings with a type prefix (`qst_`, `usr_`, …).

## Changing the API, step by step

Suppose you add a field to an endpoint's response.

1. **Decide first if it is a public API change.** A new endpoint, a changed shape or a new error
   code is a choice about the public API: add a `Proposed` line to
   [`docs/decisions/`](../decisions/INDEX.md) and wait for approval before writing code that depends
   on it (chapter 9).
2. **Edit [`spec/main.tsp`](../../spec/main.tsp).** Keep the change compatible within `/v1`, as
   [spec 6.8](../spec.md#68-compatibility-of-v1) lists: add endpoints, optional fields and values of
   open unions; do not rename, remove, require or tighten.
3. **Regenerate:** `pnpm --dir spec build`, then review the diff in `spec/generated`.
4. **Server:** `pnpm --dir server typecheck` shows every place the new type matters. Implement it,
   and test it in the matching contract suite, `server/test/<area>-contract.ts` (for example
   [`server/test/retention-contract.ts`](../../server/test/retention-contract.ts)), which
   [`test/support/contracts.ts`](../../server/test/support/contracts.ts) runs on every database.
5. **App:** `cd app && swift test` regenerates `KomadoAPI` and shows what no longer compiles. Use
   the new field in `KomadoCore`, with a test that feeds it through `MockTransport`.
6. **Update the spec documents.** Change the matching section of [`docs/spec.md`](../spec.md) and
   [`docs/spec.ja.md`](../spec.ja.md) in the same commit, and add new terms to the glossary first.
7. **Check like CI does:** `pnpm --dir spec check` fails if the committed generated files are
   stale.

## In one sentence

The API is written once in TypeSpec; the server and the app compile against what is generated from
it, so a mismatch shows up as a build failure rather than a bug in production.

Next, [chapter 8](./08-self-hosting.md) runs the server for an organization.
