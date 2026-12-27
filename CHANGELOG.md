# Changelog

The changes in each release of the komado app and the komado server that users and self-hosting
operators notice. The app and the server are released separately, under the tags `app-vX.Y.Z` and
`server-vX.Y.Z` (D-139), and each release has a section named after its tag. The form follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

> **Rules** (read before editing)
> - Add a line under `## Unreleased`, in `### App` or `### Server`, in the commit that makes a change users or self-hosting operators notice; changes inside the code alone get no line
> - Group the lines of a part under `#### Added`, `#### Changed`, `#### Fixed`, `#### Removed` or `#### Security`, and write each as one short sentence about what changed for the reader, not about the code
> - When a release is tagged, move that part's lines into a new section `## app-vX.Y.Z — YYYY-MM-DD` or `## server-vX.Y.Z — YYYY-MM-DD` right under `## Unreleased`, newest first, with their groups as `### Added` and so on. Never rewrite a released section

---

## Unreleased

## app-v1.2.1 — 2026-12-27

### Fixed

- The tools komado provides to Claude Code no longer make macOS log a provisioning profile error each time they start.

## app-v1.2.0 — 2026-12-15

### Changed

- The first-run window links the privacy policy and asks for consent to provide personal data to Cloudflare, Inc. in the United States when komado.dev is used, so people who agreed before are asked once more.
- Text that is not about Claude Code itself calls the AI that asks and receives answers "agent", for example "Copy for your agent" and "Delivered to the agent".

## app-v1.1.0 — 2026-12-14

### Changed

- The Japanese text in the app reads more naturally and uses the same words for the same things.
- Saving a new server or a new network setting for HTML files relaunches komado, so it takes effect at once.
- Opening komado shows its main window; when it starts at login it still stays in the menu bar.
- The main window says when you are not signed in, and has a button to sign in, instead of showing empty boxes.

### Fixed

- Settings… in the menu bar opens the Settings window in front of other apps.

## server-v1.0.1 — 2026-12-13

### Fixed

- Migrations now run against a Cloudflare D1 database, which holds internal tables whose columns cannot be read.

## server-v1.0.0 — 2026-12-13

### Added

- The komado API under `/v1`, with the compatibility rules of `docs/spec.md` 6.8, and the supported versions and features at `/.well-known/komado`.
- One server for Cloudflare Workers with D1 and R2, and for Node.js with SQLite or PostgreSQL and files on disk.
- A Dockerfile and a Docker Compose file to build and run a self-hosted server with PostgreSQL.
- Sign-in through OIDC, limited to your organization's domains with `SIGN_IN_DOMAINS`.
- Send-rate limits that a server can change, and secrets refused in questions, answers and replies.
- An optional retention period (`RETENTION_DAYS`) after which old questions, their files and sync events are deleted.

## app-v1.0.0 — 2026-12-13

### Added

- A menu bar app for macOS 14 or later, in English and Japanese, with a popover of the questions waiting for you and a main window with three boxes: For you, Sent and Decision log.
- Deciding a question from the app: options side by side, the asker's explainer and HTML samples in a preview, a note, and clarification requests.
- Asking a person from Claude Code through the bundled komado plugin: the skill, the MCP tools (`komado_search`, `komado_ask`, `komado_status`, `komado_cancel`, `komado_inbox`, `komado_answer`, `komado_reply`) and the hooks that bring answers back into the session that asked.
- Copy for Claude, which puts a question on the clipboard for a Claude Code session of your own.
- Connections by invite link, with favorites and recipient suggestions.
- An encrypted local cache, so past questions and decisions can be read offline.
- Signing in with Google on komado.dev, or with your organization's OIDC provider on a self-hosted server.
- Exporting your questions and decisions as one JSON file (`komado-export/1`).
- Automatic updates in official builds.
