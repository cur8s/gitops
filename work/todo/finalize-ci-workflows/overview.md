---
title: "Finalize the CI workflows"
summary: "Settle and restore the GitHub Actions workflows that gate pull requests, sign OCI and release artifacts, and publish releases."
---

# Finalize the CI workflows

The earlier workflows were a work in progress, not a finished design. They were moved out of the
live `.github/` directory into [sources](sources/.github/workflows/) while the other pre-1.0 work
was underway, which means the repository currently has no live CI and verification gates run
locally. Restoring and implementing them is the scope of this work.

## Settled decisions

### `ci.yml` (pull request and `main` gates)

- **Triggers and scope:** Runs on pushes to `main` and all pull requests with no path filtering, so
  branch-protection required checks never stall on docs-only or `work/`-only PRs. Concurrency
  cancels superseded runs per ref.
- **Runner:** Pinned `ubuntu-24.04` (`linux/amd64`).
- **Script lint:** Runs inline `bash -n` and pinned `shellcheck` per
  [Bash script standard](../../../docs/standards/bash-script-standard.md#bash-005-verify-scripts-with-bash--n-and-pinned-shellcheck)
  (no new `mise` task).
- **No manifest drift check:** Manifest drift checks were intentionally retired in commit `c5d6c55`
  and are not re-introduced in `ci.yml`.
- **Live cluster verification:**
  - Runs `mise run verify:install` (see
    [Verification](../../../docs/architecture/02-verification.md)).
  - Runs `mise run verify:upgrade` on every PR and push to `main` with full Git tag/history fetch,
    setting `VERIFY_BASELINE_REF` to the latest published stable `v*` tag (skipping cleanly when no
    stable `v*` tag exists yet).

### `release.yml` (tag publication and keyless signing)

- **Triggers and testing:**
  - Automatically runs on `push` of `v*` tags (verified against `COMPONENT_TAG` in
    [`mise.toml`](../../../mise.toml)).
  - Supports `workflow_dispatch`:
    - Real release runs must be invoked against a tag ref (`gh workflow run release.yml --ref vX.Y.Z`,
      enforcing `github.ref_type == 'tag'`) so the Sigstore OIDC certificate identity stays
      `https://github.com/cur8s/gitops/.github/workflows/release.yml@refs/tags/v...`.
    - Includes a `dry_run` boolean input for running a separate `dry-run` job on a branch to test
      checkout, `mise`, GHCR/GitHub auth checks, and `verify:install` without publishing or signing.
- **Concurrency and runner:** Per-version concurrency that never cancels an in-progress
  publication; runs on pinned `ubuntu-24.04` (`linux/amd64`).
- **Pre-publish upgrade gate:** Runs `mise run verify:upgrade` before publishing, skipping cleanly
  on the first release when no older stable `v*` tag exists.
- **Job topology (3 dependent release jobs):** Enables GitHub Actions' "Re-run failed jobs" for
  partial-failure recovery and scopes permissions to least privilege per job, aligned with
  [Publishing releases](../../../docs/architecture/04-publishing-releases.md):
  1. `publish-oci` (`contents: read`, `packages: write`): verifies tag matches `COMPONENT_TAG`,
     logs in to `ghcr.io` with `GITHUB_TOKEN`, and runs `mise run release:publish:oci`.
  2. `sign-oci` (`contents: read`, `packages: write`, `id-token: write`): runs new
     `mise run release:sign:oci` (OIDC-only in CI with pinned `cosign` in `mise.toml` so no
     personal email is logged in Rekor), verifying the signature against the workflow tag URI
     identity.
  3. `publish-gh` (`contents: write`, `packages: read`, `id-token: write`): runs
     `mise run release:publish:gh` unmodified, then signs `install.yaml` with `cosign sign-blob`
     using the same workflow identity and attaches `install.yaml.sigstore.json` to the GitHub
     Release (and verifies the bundle).
- **Local/CI task parity:**
  - Keep `release:publish:gh` runnable locally without requiring an OCI signature; `release.yml`
    enforces `sign-oci` before `publish-gh` and handles attaching `install.yaml.sigstore.json`.
  - Keep both `release:publish:oci` and `release:publish:gh` running their full `verify:install`
    checks unmodified as defense-in-depth.

### GitHub Actions conventions and maintenance

- **Action pinning and updates:** Pin all third-party GitHub Actions to immutable commit SHAs and
  add `.github/dependabot.yml` for `github-actions` updates.
- **Mise in GitHub Actions:** Use pinned `jdx/mise-action` with caching and locked installs
  following [Mise standard](../../../docs/standards/mise-standard.md).

## Implementation notes and items to verify

- **Preserved reference drafts:** [sources](sources/.github/workflows/) retains historical task and
  path names; adapt everything to the current task interface (`upstream:*`, `build:*`, `dev:*`,
  `verify:*`, `release:cut`, `release:publish:{git,oci,gh}`, plus new `release:sign:oci` /
  `install.yaml` signing) and layout (`upstream/flux.yaml`, `src/`, `rendered/deploy/flux.yaml`).
- **`cosign` pin and format:** Pin `cosign` in [`mise.toml`](../../../mise.toml), refresh
  `mise.lock` across all four locked platforms (`linux-x64`, `linux-arm64`, `macos-x64`,
  `macos-arm64`), and confirm the exact `cosign` OCI signature format compatible with Flux `v2.10.1`
  (`source-controller` `v1.10.2`) `OCIRepository.spec.verify`.
- **CI runner verification:** Confirm the pinned Kubernetes test runtime (`KUBERNETES_VERSION` /
  `K3S_IMAGE` in [`mise.toml`](../../../mise.toml); see
  [Advance the Kubernetes test runtime](../../../docs/how-to/01-local-development.md#advance-the-kubernetes-test-runtime))
  on `ubuntu-24.04` (`linux/amd64`) runners and verify `GITHUB_TOKEN` compatibility with
  `scripts/release/github.sh check-auth`.
