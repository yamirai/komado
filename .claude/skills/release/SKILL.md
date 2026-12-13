---
name: release
description: Release the komado app or the komado server. Chooses the part and the version from CHANGELOG.md and the commits since the last tag, runs the pre-release checks, moves the Unreleased lines into the release's section, pushes, waits for CI and pushes an annotated app-vX.Y.Z or server-vX.Y.Z tag. Use when asked to release, tag or cut a version of the app or the server. Not for adding a CHANGELOG line while making a change, or for building, signing or deploying, which komado-ops does from the tag.
disable-model-invocation: true
---

# Release the app or the server

The app and the server are released separately, as annotated tags `app-vX.Y.Z` and `server-vX.Y.Z`
on `main` (D-139). The tag is the release: `komado-ops` builds, signs and deploys from it, and no
workflow in this repository publishes anything (D-138, D-139, D-140). This procedure ends at the
pushed tag.

Read first: the rules at the top of `CHANGELOG.md`, and D-139, D-141 and D-142 in
`docs/decisions/distribution.md`.

## Rules

- Before step 4, show the part, the version and the release commit, and push only after the
  maintainer approves. A request that already says to publish (for example "release the server as
  1.0.1") approves both pushes, the release commit and the tag.
- Never move, delete or re-point a pushed tag. Fix a broken release with the next patch version.
- Never rewrite a released section of `CHANGELOG.md`.
- Leave `komado-ops` alone; report what it has to do instead.
- Stop and report at the first failed check. Release nothing on a red check.

## Steps

### 1. Choose the part and the version

1. Find the last tag of each part: `git describe --tags --abbrev=0 --match 'server-v*'` (and
   `'app-v*'`).
2. List the commits since then that reach the part:
   - server: `git log --oneline <last tag>..HEAD -- server/ spec/`
   - app: `git log --oneline <last tag>..HEAD -- app/ spec/generated/openapi.yaml`
3. Compare them with the part's lines under `## Unreleased` in `CHANGELOG.md` (`### Server`,
   `### App`). If a commit changes something users or self-hosting operators notice and has no
   line, stop and report it; the line is added in a commit of its own (R-108), not in the release
   commit.
4. Choose the version (D-142): only `Fixed` or `Security` lines raise the patch number; `Added`,
   `Changed` or `Removed` lines raise the minor number; the major number changes only with a new
   API version (`/v2`). A part with no lines is not released.
5. When the request did not name the part and the version, confirm them with the maintainer.

### 2. Check before releasing

1. `git status --short` prints nothing, the branch is `main`, and after `git fetch origin`,
   `git rev-parse HEAD` equals `git rev-parse origin/main`.
2. Run the steps of the part's CI jobs locally, plus `scripts/check-spdx.sh` and `gitleaks git`.
   `docs/guide/03-local-development.md` lists the jobs in "What CI runs" and their exact commands
   in "Commands by area":
   - server: `pnpm --dir server typecheck`, `pnpm --dir server test`, `pnpm --dir server build`,
     `pnpm lint`, `pnpm format:check`, and `pnpm --dir spec check` when `spec/` changed
   - app: `scripts/vendor-grdb.sh --check`, `cd app && swift test`, then the `xcodegen generate`
     and `xcodebuild` commands from the App rows of "Commands by area"
3. `swift test` and `xcodebuild` can rewrite `app/Package.resolved`. Restore it with
   `git checkout app/Package.resolved` and check again that the tree is clean.
4. Check that CI passed on `HEAD`: `gh run list --commit "$(git rev-parse HEAD)"` (a short SHA
   finds nothing), and `ci-ok` succeeded.

### 3. Write the release notes and commit them

1. Right below `## Unreleased`, above every released section, add `## <tag> — YYYY-MM-DD` with
   today's date. Move the part's lines into it, turn `#### Fixed` into `### Fixed` and so on, and
   remove the emptied `### Server` or `### App` heading. Keep `## Unreleased`, empty if nothing is
   left. Releasing both parts makes two sections, one per tag.
2. Run `pnpm format:check`, stage `CHANGELOG.md`, run `gitleaks git --staged`, and commit:

   ```text
   docs: release the <server|app> as X.Y.Z

   Why: <what the release ships and for whom>
   How: Move the part's Unreleased lines into a `<tag>` section; <patch|minor> because <lines> (D-142).

   Task: T-NNN    (one per task the release ships, when docs/backlog/ exists)
   Decision: D-142
   Assisted-by: <agent>:<model ID>
   ```

### 4. Push and wait for CI

1. `git push origin main`.
2. Find the run with `gh run list --commit "$(git rev-parse HEAD)"` and wait with
   `gh run watch <run id> --exit-status`. `ci-ok` must succeed. A commit that changes only
   `CHANGELOG.md` skips the part's job; step 2 already ran it on the same code.

### 5. Tag

The tag message is the release's section of `CHANGELOG.md`, with `## ` removed from its heading.
Write it to a temporary file outside the repository.

```sh
tag=server-vX.Y.Z
tmp="$(mktemp -d)"
awk -v tag="$tag" '$0 ~ "^## " tag " " {p=1; sub(/^## /, ""); print; next} p && /^## /{exit} p' \
  CHANGELOG.md > "$tmp/tag-message.txt"
git tag -a "$tag" -F "$tmp/tag-message.txt" <release commit>
git push origin "$tag"
git ls-remote --tags origin "$tag*"
```

The `^{}` line of `git ls-remote` must show the release commit.

### 6. Report

- The tag, the release commit, the CI result and the checks run, with their results.
- What `komado-ops` does next. It is outside this repository, so it is not verified here:
  - app: build, sign and notarize from the tag, set the version from it, and publish the
    download and the Sparkle update feed (D-094, D-098)
  - server: deploy komado.dev from the tag and apply new migrations to D1, since a Workers
    deployment does not migrate at start
- Self-hosting operators upgrade by rebuilding from the new tag (`docs/guide/08-self-hosting.md`,
  "Upgrades").
