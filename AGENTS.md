# komado

<!-- doc-setup:begin -->
## Documentation and ledgers

**Markdown ledgers record what exists; git commit messages hold the substance.**
The ledgers (`docs/backlog/`, `docs/decisions/`, `docs/glossary.md`) record what exists, one line per
entry. Commit messages hold the reasons, the deliberation and the implementation plans. Ledger entries and
commits are linked by IDs such as `T-012` and `D-003`.

### Files

| File | Contents | In git |
| --- | --- | --- |
| `README.md` | Overview for users | yes |
| `CHANGELOG.md` | Release notes: the changes users and self-hosting operators notice, under `## Unreleased` until a tag, then in a section per tag (`app-vX.Y.Z`, `server-vX.Y.Z`); the rules are at its top | yes |
| `AGENTS.md` | Instructions for coding agents (`CLAUDE.md` only imports it with `@AGENTS.md`) | yes |
| `docs/spec.md` | For developers: the implementation spec (layout, data formats, API, screens, Claude Code integration). Read before implementing | yes |
| `docs/spec.ja.md` | Japanese version of docs/spec.md with the same sections. Update it in the same commit as spec.md | yes |
| `docs/glossary.ja.md` | Japanese translation of docs/glossary.md with the same rows. Update it in the same commit as glossary.md | yes |
| `docs/decisions/` | Decisions (`D-NNN`), one file per area; `INDEX.md` holds the rules and lists the areas | yes |
| `docs/glossary.md` | Terms and their names in code | yes |
| `docs/backlog/` | Tasks (`T-NNN`), one file per Epic; `INDEX.md` holds the rules and lists the Epics | no, maintainer-local |
| `docs/guide/` | For developers and self-hosting operators: step-by-step explanations of how komado works, how to develop it and how to run a server. It explains and does not decide; `docs/spec.md`, `docs/decisions/` and `docs/glossary.md` stay the sources of truth | yes |
| `docs/guide/ja/` | Japanese version of docs/guide/ with the same files. Update it in the same commit as docs/guide/ | yes |
| `.claude/rules/` | Implementation rules for coding agents (`R-NNN`), one file per concern, loaded by Claude Code for the paths in each file's `paths:` frontmatter. One rule per line: `- **R-NNN** <imperative rule>. Basis: <path or D-NNN>`. Numbers are unique across the directory and never renumbered or reused; take the next one with `rg -o --no-filename '^- \*\*R-\d+' .claude/rules \| sort \| tail -1`. To retire a rule, keep its line and mark it `(Retired)` | yes |
| `.claude/skills/release/SKILL.md` | The release procedure for maintainers' coding agents, run as `/release`: choosing the part and the version, the checks before a release, the `CHANGELOG.md` section and the tag. It follows D-139, D-141 and D-142 and the rules at the top of `CHANGELOG.md`, and decides nothing itself | yes |
| `app/resources/ClaudePlugins/plugins/komado/skills/komado/SKILL.md` | The komado skill: content the app ships to Claude Code in its plugin (spec 8.3), not documentation for this repository | yes |

- Keep operational documentation to the files in this table. At the repository root, the only Markdown
  files allowed are `README` (including translations such as `README.<lang>.md`), `AGENTS`, `CLAUDE`,
  `CONTRIBUTING`, `CHANGELOG`, `LICENSE`, `SECURITY` and `CODE_OF_CONDUCT`.
- When another Markdown file seems necessary, check that its role doesn't overlap a ledger or a file in the
  table, and ask before creating it. Once created, add a row to the table. Generic names such as
  `SUMMARY.md`, `NOTES.md`, `PLAN.md` and `TEST_RESULTS.md` are never allowed.
- Put local reports, screenshots and scratch artifacts in `.output/`, which git ignores.
- Don't `@import` a ledger, since it would load in full every session.
  **Read the rules at the top of a ledger, or in its `INDEX.md` once split, before editing it.**
- The backlog is maintainer-local and ignored by git. `Task: T-NNN` trailers refer to it. When it is
  absent, skip the backlog steps below and never invent task IDs.
- Write repository documentation, ledgers, code comments and commit messages in English. Respond to the
  user in their preferred language.

### Workflow

- Before implementing, read the files in `docs/decisions/` for every area the work touches (listed in
  its `INDEX.md`) and don't contradict an existing decision. If the work requires contradicting one,
  report it and wait for instructions.
- Before writing code for a choice about architecture, dependencies, the data model, a public API or
  authentication, append one line to its area's file in `docs/decisions/` with the status `Proposed`. Change it to
  `Accepted` once approved; until then, write no code that depends on it.
- When starting a task, mark it doing in its Epic's file in `docs/backlog/`, present an implementation
  plan, and **wait for approval before writing code**.
- Check `docs/glossary.md` before naming a new concept (see Terms).
- When asked about past reasons, check `git log --grep` instead of guessing.

### Terms

- `docs/glossary.md` holds every term definition. Code, ledgers, commit messages and conversation use its
  spellings.
- Check it before naming a new concept. Use the existing term when there is one; otherwise add the term
  **before** using it.
- Don't use the words in the Avoid column, and never create two terms for the same thing.
- If an instruction uses a spelling that differs from the glossary or a word from the Avoid column, point
  it out instead of silently replacing it.
- When renaming, keep the old name in the Former name column and replace it in code and ledgers in the
  same commit. A rename that reaches a public API or the data model needs a line in `docs/decisions/`
  first.
- Follow the format rules at the top of the glossary.

### Commit messages

Use this format for every commit. Don't make summary-only commits such as `update`, `fix` or `wip`.

```text
<type>(<scope>): <one-line summary>

Why: <background in one to three sentences>
How: <the approach taken; the core of the decision, not implementation details>
Alternatives: <options considered and not taken, and why; omit if none>
Impact: <debt taken on or constraints this creates; omit if none>

Task: T-NNN
Decision: D-NNN
Assisted-by: <agent>:<model ID>
```

- Use Conventional Commits types such as `feat`, `fix`, `docs`, `refactor`, `test`, `chore` and `ci`,
  with an optional scope naming the module changed.
- `Task:`, `Decision:` and `Supersedes:` are git trailers with one reference per line; several are
  allowed.
- A change that involves a decision always carries `Decision:`. A change with a related task always
  carries `Task:`. A commit that overturns a decision also carries `Supersedes: D-NNN` for the old one.
- To settle a decision before any code depends on it, the commit that updates `docs/decisions/`
  carries `Decision:` and gives the reasons in its body.
- An agent-assisted commit ends with exactly one `Assisted-by:` trailer, for example
  `Assisted-by: Claude:claude-opus-5-5`. Add no `Co-Authored-By:` trailer and no generated-by notice.
- A squash merge keeps the body and the trailers in the squashed message.

Look up history with:

```sh
git log --grep='Decision: D-003'          # everything about one decision
git log --grep='Task: T-012' --stat       # what one task changed
git log --oneline -- docs/decisions/ docs/decisions.md   # decisions in the order they were added
```

### Splitting a ledger

When a ledger meets a split signal in its header, report it instead of starting. After approval:

1. Do it in one go. A staged migration scatters information across two places.
2. Never renumber IDs, since commit trailers would stop resolving.
3. Create `INDEX.md` (one entry per line) in the new directory and move the ledger's rules there.
4. Rewrite this section, including the file table, for the new layout.
5. Keep the migration commit free of anything other than the move.

### OSS and information handling

This repository is public OSS (D-138). Treat source, examples, commit messages, issues and release
artifacts as public.

- Use fictional or sanitized examples. Never add employer or customer material, internal domains, private
  project names, credentials or tokens.
- Avoid personal email addresses, home-directory paths and machine details in fixtures and documentation.
  Use repository-relative paths, temporary directories and reserved example domains such as
  `example.com`.
- Only contribute code and assets whose redistribution rights are established, and check the license of a
  runtime dependency before adding it.
- Inspect staged changes before describing them as safe to publish. Don't rely on a developer's global
  ignore configuration.
<!-- doc-setup:end -->
