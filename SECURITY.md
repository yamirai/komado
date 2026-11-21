# Security policy

## Reporting a vulnerability

Report vulnerabilities through GitHub private vulnerability reporting on this repository
(**Security** tab → **Report a vulnerability**). Do not open a public issue, pull request or
discussion for a vulnerability.

Include what you can of the following:

- the affected component (`app/`, `server/`, `spec/`, or the komado.dev service)
- the version, tag or commit
- steps to reproduce, and the impact you expect

## How reports are handled

1. The maintainers confirm the report in the private advisory.
2. The fix is developed in a private fork of this repository.
3. The fix is applied to komado.dev first, then published in a release together with the advisory.

## Supported versions

Fixes go into the latest release of the app (`app-v*` tags) and of the server (`server-v*` tags).
Self-hosted servers need to update to that server release.

## Scope

In scope: the Mac app, `komado-mcp`, the hooks executable, the server, and komado.dev.
The threats the design defends against are listed in section 9 of [docs/spec.md](docs/spec.md).
