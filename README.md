<!-- SPDX-License-Identifier: Apache-2.0 -->
# komado

komado lets an engineer's coding agent (Claude Code) ask a PdM or a designer for a decision, records the
decision, and brings it back to the work. It is a Mac menu bar app and a server.

- The asking agent prepares a question card; the person decides in the komado app.
- Answers come back to the session that asked, wrapped as a record of a decision.
- Neither the app nor the server calls an AI API.

When Claude Code asks whether komado's tools may run, allow `komado_answer` and `komado_reply` one
call at a time rather than permanently: they send in your name, and a question someone else wrote
should never be able to send them without you seeing the call.

komado.dev is a free sample service, which the app connects to at `https://app.komado.dev`: posts
are deleted within 90 days, with no guarantee of availability. For a team, run your own server.

## Building from source

The developer guide starts at [docs/guide/README.md](docs/guide/README.md). In short, with Node.js,
pnpm, Xcode and XcodeGen installed:

```sh
pnpm install                 # the server and the API contract
pnpm --dir server test
cd app && swift test         # the app's logic
xcodegen generate            # then open Komado.xcodeproj in Xcode
```

[Local development](docs/guide/03-local-development.md) lists every command, and
[Contributing](docs/guide/09-contributing.md) explains how changes are made and recorded.

## Running your own server

The server is a Node.js container that keeps its data in PostgreSQL or SQLite. People sign in with
your organization's OpenID Connect provider.

### 1. Register komado with your sign-in provider

Create a public native client (no client secret) that allows PKCE and this redirect URI:

```text
dev.komado.app:/oauth2redirect
```

Note the issuer URL and the client ID. komado asks for the `openid` and `email` scopes. The server
checks the verified address only when `SIGN_IN_DOMAINS` is set, and never stores it.

### 2. Start the server with Docker Compose

From `server/`, create a `.env` file next to `docker-compose.yml` (never commit it):

```sh
POSTGRES_PASSWORD=<a long random value>
OIDC_ISSUER=https://id.example.com
OIDC_CLIENT_ID=<the client ID>
ASSET_SIGNING_KEY=<a long random value>
PUBLIC_ORIGIN=https://komado.example.com
# Optional
SIGN_IN_DOMAINS=example.com
RETENTION_DAYS=90
```

Then build and start it:

```sh
docker compose up -d
```

The server applies its database migrations at start. It listens on `127.0.0.1:8787` with plain
HTTP, so put an HTTPS reverse proxy for `PUBLIC_ORIGIN` in front of it. The app connects only over
HTTPS.

To run an image built elsewhere instead of building, set `KOMADO_IMAGE` to it.

### Settings

| Variable | Meaning |
| --- | --- |
| `OIDC_ISSUER` | Your provider's issuer URL. Defaults to Google |
| `OIDC_CLIENT_ID` | The client ID from step 1 (required) |
| `ASSET_SIGNING_KEY` | Signs the short-lived URLs for images and HTML (required) |
| `PUBLIC_ORIGIN` | The HTTPS address the app uses, such as `https://komado.example.com` (required) |
| `DATABASE_URL` | PostgreSQL connection string. Without it, the server uses SQLite at `SQLITE_PATH` |
| `SQLITE_PATH` | SQLite file. Defaults to `/data/komado.db` in the image |
| `ASSET_DIR` | Where uploaded images and HTML are kept. Defaults to `/data/assets` in the image |
| `SIGN_IN_DOMAINS` | Comma-separated email domains allowed to sign in. Empty allows every account of the provider |
| `RETENTION_DAYS` | Days a question is kept after its last change; older questions, their files and older sync events are deleted once a day. Without it, they are kept without limit |
| `LIMIT_<NAME>` | Send-rate limits, such as `LIMIT_QUESTIONS_PER_HOUR` |

Keep `/data` and the PostgreSQL data on encrypted storage, and back them up.

### 3. Point the app at your server

In komado's Settings, on the Advanced tab (or in the first-run window before signing in), choose
**Change…** next to the server, enter `https://komado.example.com`, and choose **Save and Relaunch**.
The app checks `https://komado.example.com/.well-known/komado` first, then opens again. The same setting is `server` in
`~/.komado/config.toml`.

## Organizations with zero data retention

komado itself calls no AI API: question cards, answers and files go only to the komado server you
choose. For an organization that uses Claude Code with zero data retention:

- **Point every Mac at your server.** Set `server` in `~/.komado/config.toml` so nobody signs in to
  komado.dev by mistake.
- **Distribute the komado plugin centrally**, through Claude Code's managed settings, instead of
  letting each user connect it. The plugin holds the komado skill, the MCP server and the hooks, and
  the app carries it in its own marketplace folder. For an app in `/Applications`, the settings are:

  ```json
  {
    "extraKnownMarketplaces": {
      "komado": {
        "source": { "source": "directory", "path": "/Applications/Komado.app/Contents/Resources/ClaudePlugins" }
      }
    },
    "enabledPlugins": { "komado@komado": true }
  }
  ```

  The app then shows the plugin as connected, since Claude Code reads it from the app's own folder.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

The app icon and the menu bar images were made by the komado project and are covered by the same
license. The komado name and icon also identify this project: you may use them to refer to komado,
but not to suggest that the project endorses something, or as the name or icon of a different
product.

komado is not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of
Anthropic.
