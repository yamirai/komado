---
paths:
  - "server/src/**"
---

# Server: layers, routes and errors

`docs/guide/05-server.md` explains one core with two entries and how a request flows.

## Layers

- **R-020** Keep `src/core` free of platform code: it imports neither `src/adapters` nor `src/entry`, and uses no `node:*`, `cloudflare:*`, `process.env` or driver types, only web APIs, Hono, Kysely, jose and `@komado/spec`. Basis: D-005, `docs/guide/02-architecture.md` ("Inside the server")
- **R-021** Put platform code in `src/adapters` as thin factories that implement a core interface (such as `AssetStorage`), and in `src/entry`, which builds `AppDeps` and calls `createApp`. Basis: `server/src/core/assets/storage.ts`, `server/src/entry/workers.ts`, `server/src/entry/node.ts`
- **R-022** Pass a new runtime dependency or setting to core as a field of `AppDeps`, read on both runtimes through `settings.ts`. Basis: `server/src/core/env.ts`, `server/src/core/settings.ts`
- **R-023** Take the current time that stored timestamps, expiries and limits depend on from the injected `clock`, never from `new Date()` or `Date.now()` in core, so tests can move time; only `newId` keeps its own clock, for the ULID's order. Basis: `server/src/core/app.ts`, `server/src/core/ids.ts`, `server/test/support/harness.ts`

## Routes

- **R-024** Write a route module as `export function xRoutes(deps: AppDeps)` returning a chained `new Hono<AppEnv>()`, and mount it in `app.ts` under `/v1`. Basis: `server/src/core/app.ts`, `server/src/core/routes/questions.ts`
- **R-025** Guard a route with `requireMember(deps)`; use `requireUser` only for what a user does before choosing an ID, and no guard only for sign-in. Basis: `server/src/core/env.ts`, `server/src/core/routes/me.ts`, `server/src/core/routes/auth.ts`
- **R-026** Read every JSON body with `readBody(c, validateXRequest)` from `@komado/spec/validators`; check query and path parameters by hand and throw `ProblemError`. Basis: `server/src/core/validate.ts`, `server/src/core/routes/sync.ts`, `server/src/core/routes/decisions.ts`
- **R-027** Check rules that span several fields after schema validation, in a domain function such as `checkCard` or `checkAnswer`, which answers 422 `invalid_card` or `invalid_answer`. Basis: `server/src/core/questions.ts`, `server/src/core/answers.ts`
- **R-028** Keep handlers thin: validate, call a core function, and answer with `c.json(...)`, 201 for a create, or `c.body(null, 204)`. Basis: `server/src/core/routes/questions.ts`, `server/src/core/routes/invites.ts`
- **R-029** Refer to contract types through `Schemas` from `contract.ts` (`type X = Schemas["X"]`). Basis: `server/src/core/contract.ts`, `server/src/core/questions.ts`
- **R-030** Turn rows into API objects with `toX` mappers, and leave out an absent optional field rather than sending `null`. Basis: `server/src/core/users.ts` (`toUserSummary`, `toMe`), `server/src/core/questions.ts` (`toDecision`)

## Errors

- **R-031** Answer a client error with `ProblemError(status, code, title, detail?)` and a code listed in `ProblemCode`; reuse the existing factories (`questionNotFound`, `invalidCard`, `rateLimited` and the like). Basis: D-035, D-130, `server/src/core/problem.ts`
- **R-032** Throw a plain `Error` only for a broken invariant or a startup configuration error; `onError` turns it into a 500 `internal` with no details. Basis: `server/src/core/app.ts`, `server/src/core/settings.ts`, `server/test/errors.node.test.ts`
- **R-033** Recognise a unique-key conflict with `isUniqueViolation` and either map it to a problem or retry, rethrowing anything else. Basis: `server/src/core/db-errors.ts`, `server/src/core/routes/me.ts`, `server/src/core/users.ts`

## Style

- **R-034** Name functions by what they do on a miss: `findX` returns `undefined`, `loadX` throws a 404, `xFor(db, viewer)` builds a query limited to what the viewer may see, and `checkX`, `assertX` and `rejectX` throw. Basis: `server/src/core/questions.ts`, `server/src/core/connections.ts`, `server/src/core/scope.ts`, `server/src/core/limits.ts`
- **R-035** Use named exports; a default export only where a tool requires it. Basis: `server/src/entry/workers.ts`, `server/vitest.config.ts`
- **R-036** Run independent reads together with `Promise.all`, and bound the parallelism of storage deletes. Basis: `server/src/core/routes/sync.ts`, `server/src/core/account.ts`, `server/src/core/assets/lifecycle.ts`
