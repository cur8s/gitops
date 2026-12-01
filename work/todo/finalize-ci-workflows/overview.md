---
title: "Finalize the CI workflows"
summary: "Settle and restore the GitHub Actions workflows that gate pull requests, sign OCI artifacts, and publish releases."
---

# Finalize the CI workflows

The earlier workflows were a work in progress, not a finished design. They were moved out of the
live `.github/` directory into [sources](sources/.github/workflows/) while the other pre-1.0 work
was underway, which means the repository currently has no CI and the gates run locally. Restoring
and settling them is the scope of this work:

- `ci.yml` runs the drift, lint, and verification gates (`mise run verify:install` and, where
  applicable, `mise run verify:upgrade`; see
  [Verification](../../../docs/architecture/02-verification.md)) on pushes to `main` and on pull
  requests.
- `release.yml` runs on a `v*` release tag (matching `COMPONENT_TAG` in `mise.toml`): logs in to
  `ghcr.io` with `GITHUB_TOKEN`, then runs the runner-agnostic release tasks documented in
  [Publishing releases](../../../docs/architecture/04-publishing-releases.md)
  in order:
  1. `mise run release:publish:oci` (verifies clean tagged checkout + `origin`, runs
     `verify:install`, pushes reproducible OCI artifact, verifies remote digest and `cur8s.io/*`
     annotations).
  2. `mise run release:sign:oci` *(to be added with `cosign` pin in `mise.toml` as part of this
     CI/signing work — keyless Sigstore/OIDC signing using `id-token: write`, verifying
     against the workflow URI identity `https://github.com/cur8s/gitops/.github/workflows/release.yml@refs/tags/v...`
     so no personal email is logged in Rekor)*.
  3. `mise run release:publish:gh` (verifies GHCR artifact matches `vX.Y.Z@sha1:<HEAD>`, creates
     the GitHub Release with `install.yaml` and verified OCI digest, and verifies the download).
  Splitting these into dependent jobs (or steps) lets GitHub Actions' "Re-run failed jobs" recover
  a partial failure cleanly without re-running earlier steps.

The preserved workflow sources retain historical task and path examples. Adapt callers to the
current task interface (`upstream:*`, `build:*`, `dev:*`, `verify:*`, `release:cut`,
`release:publish:{git,oci,gh}`, `release:sign:oci`) and implemented layout: captured
`upstream/flux.yaml`, authored `src/`, and committed `rendered/deploy/flux.yaml`.

Incorporate these CI concerns:

- **CI release safety:** per-version concurrency that never cancels an in-progress publication;
  third-party GitHub Actions pinned to immutable commit SHAs; tag check in `release.yml` matching
  `COMPONENT_TAG` in `mise.toml`; least-privilege permissions (`contents: write`, `packages: write`,
  `id-token: write` for keyless OIDC signing); and alignment with the safeguards in
  [Publishing releases](../../../docs/architecture/04-publishing-releases.md).
- **Keyless signing & optional extensions (to review):**
  - Keep `release:sign:oci` OIDC-only in CI so every signed Cur8s artifact carries the workflow URI
    identity rather than a personal email, matching consumer `OCIRepository.spec.verify` policies.
  - *Proposal:* support `workflow_dispatch` (with a `tag` input) in `release.yml` (or a dedicated
    signing workflow) so a developer can trigger CI signing/publication for an already-pushed tag
    from a laptop via `gh workflow run`.
  - *Proposal:* decide whether to also attach cryptographic verification for the GitHub Release
    `install.yaml` asset (either `cosign sign-blob` uploading `install.yaml.sigstore.json` or
    `actions/attest-build-provenance` verified with `gh attestation verify`).
- **Mise in GitHub Actions:** action pinning, caching, and locked installs following
  [Mise standard](../../../docs/standards/mise-standard.md).
- **CI runner architecture:** running the pinned Kubernetes test runtime (`KUBERNETES_VERSION` /
  `K3S_IMAGE` in [`mise.toml`](../../../mise.toml); see
  [Advance the Kubernetes test runtime](../../../docs/how-to/01-local-development.md#advance-the-kubernetes-test-runtime))
  on CI's `linux/amd64` runners.
