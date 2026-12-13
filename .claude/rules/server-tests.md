---
paths:
  - "server/test/**"
---

# Server: tests

`docs/guide/05-server.md` ("Tests") and `docs/guide/03-local-development.md` explain the Vitest
projects and the four databases.

- **R-058** Test behaviour in a shared `*-contract.ts` suite that exports `xContract(openDb)` and calls `useHarness`; register a new suite in `test/support/contracts.ts`, so it runs on PGlite, SQLite, PostgreSQL through `pg`, and D1. Basis: D-040, `server/test/support/contracts.ts`, `server/test/retention-contract.ts`
- **R-059** Use a `*.node.test.ts` or `*.workers.test.ts` file only for a test that depends on one runtime. Basis: `server/vitest.config.ts`, `server/test/storage.node.test.ts`
- **R-060** Move time with the harness's `setNow` and `advance`, never with real waits or timers. Basis: `server/test/support/harness.ts`, `server/test/sync-contract.ts`
- **R-061** Call the API through `h.call` or `h.request` and build state with the fixtures in `test/support/members.ts`, rather than writing rows directly. Basis: `server/test/support/members.ts`
- **R-062** Give the members of each test names of their own, for example with a suffix, since a harness's database is shared between tests and D1 may share it between suites. Basis: `server/test/retention-contract.ts`, `server/test/sync-contract.ts`
- **R-063** Check an error by its status and `toMatchObject({ code })`, not by its title. Basis: `server/test/auth-contract.ts`, `server/test/answers-contract.ts`
