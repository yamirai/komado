---
paths:
  - ".github/**"
  - "scripts/**"
  - "server/Dockerfile"
  - "server/docker-compose.yml"
  - "app/Vendor/**"
---

# CI, scripts and build inputs

`docs/guide/03-local-development.md` ("What CI runs") explains the jobs and the lockfile.

- **R-099** After adding or changing a `uses:` line, run `gh actions-lock` and commit `.github/workflows/actions.lock` with it; never edit the lockfile by hand, and refer to the repository's own actions as `$/.github/actions/…`. Basis: D-103, `.github/workflows/actions.lock`, `.github/workflows/ci.yml`
- **R-100** Pin container images by digest, in the workflow and in the server's Dockerfile and compose file. Basis: D-103, `.github/workflows/ci.yml`, `server/Dockerfile`
- **R-101** When a path starts to matter to a CI job, add it to `scripts/ci-changes.sh`, and add a new job to the `needs` of `ci-ok`, the single required check, and to the jobs its last step checks, with the same condition as the job's `if`. Basis: `scripts/ci-changes.sh`, `.github/workflows/ci.yml`
- **R-102** Change the vendored GRDB only through `scripts/vendor-grdb.sh` and `app/Vendor/GRDB.patch`. Basis: D-091, `scripts/vendor-grdb.sh`
- **R-103** Add no workflow that publishes a package, an image or a release; official builds come from `komado-ops`. Basis: D-138, D-139, D-140
