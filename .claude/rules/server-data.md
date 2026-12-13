---
paths:
  - "server/src/**"
  - "server/migrations/**"
---

# Server: data, migrations, events and retention

`docs/guide/05-server.md` explains what the database holds, how `/sync` decides what a user sees,
how a question's state changes safely and the daily retention run.

## Queries

- **R-037** Query with the Kysely builder on `db: Kysely<Database>`, passed as the first parameter of a domain function. Use raw `sql` only for typed, portable fragments, and no dialect-specific SQL or JSON functions outside migrations. Basis: D-033, `server/src/core/schema.ts`, `server/src/core/limits.ts`, `server/src/core/questions.ts`
- **R-038** Keep stored values portable across D1, SQLite and PostgreSQL: text IDs, ISO 8601 text timestamps compared as strings, 0/1 integers for booleans (`Flag`) and JSON as text; wrap numbers read from the database in `Number(...)`. Basis: D-057, `server/src/core/schema.ts`, `server/src/core/transitions.ts`
- **R-039** Do not rely on transactions, which D1 lacks: make a racing write one conditional statement, and undo an earlier write by compensation (`undoTransition`) when a later one fails. Basis: `server/src/core/transitions.ts`, `server/src/core/questions.ts`
- **R-040** Stay within D1's 100 bound values per statement: chunk `IN` lists with `inListChunks` and inserts with `ROWS_PER_INSERT`. Basis: `server/src/core/db-limits.ts`, `server/src/core/events.ts`
- **R-041** Compute time offsets with `isoAfter` and `isoBefore`. Basis: `server/src/core/time.ts`
- **R-042** Make IDs with `newId(prefix)`; a new prefix is a data model change that needs a decision. Basis: D-063, `server/src/core/ids.ts`

## Migrations

- **R-043** Add a schema change as a new `NNNN_snake_name` entry at the end of `server/migrations/index.ts`, with only `up`, and never edit an entry that has been committed. Basis: `server/migrations/index.ts`, `server/test/db-contract.ts`
- **R-044** In a migration, name constraints and indexes explicitly and say in a comment why the change exists; update the row types in `server/src/core/schema.ts` in the same commit. Basis: `server/migrations/index.ts`, `server/src/core/schema.ts`

## Events, `/sync` and retention

- **R-045** Write events through `events.ts` (`emit`, `emitRows`, `emitToParties`) from the core domain function, after its write succeeded, as one row for each user who may see the change. Basis: `server/src/core/events.ts`, `server/src/core/answers.ts`
- **R-046** When adding an event type, add it to the union in `events.ts`, resolve it in `routes/sync.ts`, add it to the contract's open `SyncEvent` union, and decide in `retention.ts` whether its latest event per entity is kept or it goes by age. Basis: D-129, D-136, `server/src/core/events.ts`, `server/src/core/routes/sync.ts`, `server/src/core/retention.ts`
- **R-047** In `/sync`, return the current state through loaders limited to the viewer and skip entities the viewer can no longer see; keep the cursor `<seq>.<ms>`, its settling time and its expiry. Basis: D-081, D-133, `server/src/core/routes/sync.ts`
- **R-048** In retention and account deletion, delete stored files before their rows, and delete in bounded batches. Basis: D-088, `server/src/core/retention.ts`, `server/src/core/account.ts`
