---
paths:
  - "server/src/**"
---

# Server: access, input and secrets

- **R-049** Read questions, decisions, replies and assets through the functions in `scope.ts`, which take the signed-in user. A function that must read a question directly checks the party itself, as `transitions.ts` does. Basis: D-014, `server/src/core/scope.ts`, `server/src/core/transitions.ts`
- **R-050** Answer a non-party with 404, as if the resource did not exist, and a party in the wrong role with 403 `not_asker` or `not_recipient`; declare the role an action needs in `TRANSITIONS`, and also condition the update on it. Basis: D-014, `server/src/core/transitions.ts`, `server/test/scope-contract.ts`
- **R-051** Require a connection before an exchange between two users with `assertMayExchange`. Basis: D-113, `server/src/core/connections.ts`
- **R-052** Run `rejectSecrets` on free text from users (card, answer note, reply body, HTML upload) before storing it, and name only the kind of secret found, never its value. Basis: `docs/spec.md` 9, `server/src/core/secrets.ts`
- **R-053** Check send-rate limits and quotas from `limits.ts` before the write. A new limit is configurable, answers 429 `rate_limited` and needs a decision. Basis: D-036, `server/src/core/limits.ts`
- **R-054** Make tokens from secure random bytes and store only their SHA-256 hash. Basis: D-058, `server/src/core/auth/tokens.ts`, `server/src/core/auth/sessions.ts`
- **R-055** Build invite links and signed URLs from `publicOrigin`, never from the request's origin on Node.js. Basis: D-104, `server/src/core/routes/assets.ts`
- **R-056** Do not store or log e-mail addresses, tokens or request contents; keep the only error log in `onError`. Basis: D-007, D-080, D-088, `server/src/core/auth/oidc.ts`, `server/src/core/app.ts`
- **R-057** Check uploaded files by declared size, hash, media type and first bytes, and serve them with `nosniff`, a sandbox CSP and HTML as an attachment. Basis: D-065, `server/src/core/assets/content.ts`, `server/src/core/routes/assets.ts`
