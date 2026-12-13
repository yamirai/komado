---
paths:
  - "spec/**"
---

# API contract (`spec/`)

`docs/guide/07-api-contract.md` explains the pipeline and walks through an API change step by step.

- **R-009** Keep every change within `/v1` compatible as `docs/spec.md` 6.8 lists: add endpoints, optional request fields, response fields and values of open unions only. Renaming, removing, requiring, tightening a limit or changing a meaning needs `/v2` and a decision. Basis: D-134, D-020
- **R-010** Put versioned operations in `namespace V1` under `@route("/v1")`. Only discovery (`/.well-known/komado`) stays unversioned, with `@useAuth(NoAuth)`. Basis: D-054, `spec/main.tsp`
- **R-011** Give a feature added after v1.0 a name in `WellKnown.features`, so the app uses it only with a server that lists it. Basis: D-132, `spec/main.tsp`
- **R-012** Write a set of enumerated values as an open union: lower_snake string literals plus a bare `string` member. Basis: D-129, `spec/main.tsp` (`QuestionKind`, `QuestionState`)
- **R-013** Write a union of models that a later version may extend with an `Unknown*` fallback model marked `@OpenAPI.extension("x-komado-unknown", true)`, and also `@JsonSchema.extension("x-komado-unknown", true)` when the union is emitted as JSON Schema. Do not mark such a union `@oneOf`, since the fallback overlaps the known members. Basis: D-129, `spec/main.tsp` (`AssetRef`, `UnknownSyncEvent`), `spec/scripts/close-schemas.mjs`
- **R-014** Add a new error code to `ProblemCode` at its alphabetical position with a `/** <status>: <meaning> */` comment, and add its status to `ProblemResponse` if it is new. Basis: D-130, D-035, `spec/main.tsp`
- **R-015** Name a request body `*Request` and mark it `@jsonSchema`, so the server validates it with the generated Ajv validator. Basis: D-128, D-059, `spec/main.tsp`
- **R-016** Declare field limits in the contract with `@maxLength`, `@maxItems` and `@minValue`, and give every free string in a request body a length limit. Basis: D-055, D-099
- **R-017** Declare a resource ID as `scalar XxxId extends string` with an `@pattern` of its type prefix and a ULID. Basis: D-063, `spec/main.tsp`
- **R-018** Use PascalCase for models and unions and camelCase for properties; put shared fields in a `*Fields` model and spread it. Basis: `spec/main.tsp` (`AnswerFields`, `ImageAssetFields`)
- **R-019** After editing `spec/main.tsp`, run `pnpm --dir spec build` and commit the changed `spec/generated` files in the same commit. Basis: D-038, `spec/package.json`
