# 9. Contributing

[Guide index](./README.md) · Previous: [8. Running your own server](./08-self-hosting.md)

This chapter answers: where decisions, terms and tasks are recorded, what to do before writing
code, how to write a commit, and what to check before sending it. The rules themselves are in
[`AGENTS.md`](../../AGENTS.md); this chapter explains how they fit together.

## Where things are written down

The repository keeps short **ledgers** that record what exists, one line per entry, and puts the
reasoning in commit messages. IDs link the two.

| File | Records | Linked from commits by |
| --- | --- | --- |
| [`docs/decisions/`](../decisions/INDEX.md) | Decisions `D-NNN`, one file per area: `Proposed` → `Accepted` → `Superseded by D-NNN` | `Decision: D-NNN`, `Supersedes: D-NNN` |
| [`docs/glossary.md`](../glossary.md) | Every term, its definition, its name in code and words to avoid | — |
| `docs/backlog/` | Tasks `T-NNN`, one file per Epic (kept on the maintainer's machine, not in git) | `Task: T-NNN` |
| [`docs/spec.md`](../spec.md) | How komado must behave | — |

To learn why something is the way it is, search the history instead of guessing:

```sh
git log --grep='Decision: D-088'          # everything about one decision
git log --grep='Task: T-131' --stat       # what one task changed
```

## Before writing code

1. **Read the decisions** that touch your change. If the change would contradict one, raise it
   instead of working around it.
2. **Propose a decision** before writing code for a choice about the architecture, a dependency,
   the data model, a public API or authentication: append a line with the status `Proposed`, and
   change it to `Accepted` once approved. To overturn a decision, append a new one and mark the old
   one `Superseded by D-NNN`; existing lines are never rewritten.
3. **Check the glossary** before naming anything. Use the existing term; add a new one before you
   use it; never use the words in its Avoid column (for example, write "ID", not "handle", in
   prose).
4. **Note what users notice.** A change that users or self-hosting operators notice adds a line
   under `## Unreleased` in [`CHANGELOG.md`](../../CHANGELOG.md), in the same commit (D-141).
5. **Update the spec with the behavior.** A change in behavior updates [`docs/spec.md`](../spec.md)
   and [`docs/spec.ja.md`](../spec.ja.md) in the same commit, and a new term updates both
   glossaries. This guide and its Japanese version follow the same rule.

## Writing the commit

Every commit uses this form:

```text
feat(app): show the last user's cache when the server cannot be reached at launch

Why: <the background in one to three sentences>
How: <the approach and the core of the decision>
Alternatives: <options not taken and why; omit if none>
Impact: <debt or constraints this creates; omit if none>

Task: T-131
Decision: D-091
```

- The type is a Conventional Commits type (`feat`, `fix`, `docs`, `refactor`, `test`, `chore`,
  `ci`) with an optional scope such as `app`, `server`, `spec` or `decisions`.
- One commit, one purpose.
- `Task:` refers to the maintainer's backlog, which is not in git; leave it out when you have no
  task ID, and never make one up. A change that involves a decision always carries `Decision:`.
- A commit an agent helped with ends with exactly one `Assisted-by: <agent>:<model ID>` trailer and
  no `Co-Authored-By`.

## Before sending

| Check | Command |
| --- | --- |
| JavaScript tests and types | `pnpm test`, `pnpm typecheck` |
| Lint and format | `pnpm lint`, `pnpm format:check` |
| Generated API files are current | `pnpm --dir spec check` |
| App | `cd app && swift test`, then the `xcodebuild` from chapter 3 |
| Vendored GRDB unchanged | `scripts/vendor-grdb.sh --check` |
| License headers | `scripts/check-spdx.sh` |

CI runs the same checks for the areas you changed (chapter 3). Every source file starts with
`SPDX-License-Identifier: Apache-2.0`.

## Treat everything as public

Write the source, examples, commit messages and issues for anyone to read (D-138):

- Use fictional examples and reserved domains such as `example.com`; never add employer or
  customer material, internal domains, credentials or tokens.
- Avoid personal e-mail addresses, home-directory paths and machine details in fixtures and
  documentation.
- Add a dependency only after checking its license. When the app links it or the server bundle
  folds it in, add its copyright notice, and the NOTICE text of an Apache-2.0 package, to
  [`NOTICE`](../../NOTICE); compare `NOTICE` with `app/Package.resolved` and the packages listed in
  `server/dist/THIRD_PARTY_LICENSES.txt` after `pnpm --dir server build` whenever dependencies change,
  and rerun `scripts/app-third-party-licenses.sh` (after `swift test` and an Xcode build) when the
  app's change.

Security problems are reported privately, as described in [`SECURITY.md`](../../SECURITY.md).

## In one sentence

Decide in `docs/decisions/`, name things from the glossary, explain the reasons in the commit,
and let the same checks CI runs pass before you send the change.
