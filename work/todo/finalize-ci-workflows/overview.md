---
title: "Finalize the CI workflows"
summary: "Restore hosted fresh-install verification, then add upgrade coverage and signed release publication."
---

# Finalize the CI workflows

The earlier workflow drafts moved from `.github/` to [sources](sources/.github/workflows/) during
the pre-1.0 work. Maintainers ran verification locally after that move.

The [execution plan](plan.md) builds on the passing release rehearsal to prove staging publication,
signing, and recovery before enabling automatic publication.

## Settled decisions

### `ci.yml` (fresh-install checks on `main`)

- **Runners:** The `Verify` job runs on `ubuntu-24.04` (`linux/amd64`) and `ubuntu-24.04-arm`
  (`linux/arm64`). Both jobs finish independently so each architecture reports its result.
- **Manifest drift:** Commit `c5d6c55` retired the drift check. The fresh-install check exercises
  the committed manifests.
- **Live cluster verification:** Runs `mise run verify:install`. See
  [Verification](../../../docs/architecture/02-verification.md).
- **Hosted result:** The first x86 job passed in 47 seconds. GitHub used the locked action
  commits, Flux reconciled the tested OCI digest, and k3d removed the verification cluster.
  [First hosted CI run](https://github.com/cur8s/gitops/actions/runs/46724347651)
- **Follow-up decisions:** Revisit pull request checks, required checks, and hosted shell lint
  as needed. The
  [Bash script standard](../../../docs/standards/bash-script-standard.md#bash-005-verify-scripts-with-bash--n-and-pinned-shellcheck)
  defines the lint commands if they are added.

#### Fresh-install trigger

A push to `main` starts the job when at least one changed path matches this filter. The job tests
the resulting branch tip once, including when a push contains multiple commits.

```yaml
on:
  push:
    branches:
      - main
    paths:
      - 'rendered/**'
      - '.mise/**'
      - 'scripts/**'
      - 'test/**'
      - 'mise.toml'
      - 'mise.lock'
      - '.github/workflows/ci.yml'
      - '.github/workflows/actions.lock'
```

### `verify-upgrade.yml` (manual upgrade and recovery)

Dispatch `Verify upgrade` against `main` or a branch. Both runners fetch Git history and tags, then
run `mise run verify:upgrade` with the published baseline commit pinned in
[`mise.toml`](../../../mise.toml). Supply the optional `baseline_ref` input to rehearse from a
different tag or commit. The task validates the baseline before creating a cluster.

The first hosted dispatch used the pinned `v0.1.0` commit on both runners. Upgrade, recovery, and
cluster cleanup passed on x86_64 and ARM64. The fresh-install workflow for the same revision
verified the same OCI digest. [Upgrade run](https://github.com/cur8s/gitops/actions/runs/46802086849)
· [Fresh-install run](https://github.com/cur8s/gitops/actions/runs/46802035999)

### `release.yml` (tag publication and keyless signing)

- **Hosted rehearsal:** The branch dry run passed on x86_64 and ARM64. The workflow token read
  GitHub release metadata and authenticated to GHCR with `packages: read`. Both runners verified
  the same candidate OCI digest through fresh install and upgrade from pinned `v0.1.0`, then
  cleaned up their clusters. [Passing release rehearsal](https://github.com/cur8s/gitops/actions/runs/46804043017)
- **Triggers and testing:**
  - After the release rehearsal and staging verification pass, runs on `push` of protected `v*`
    tags that match `COMPONENT_TAG` in [`mise.toml`](../../../mise.toml) and point to a commit on
    `main` with passing CI.
  - Supports `workflow_dispatch`:
    - Real release runs must be invoked against a tag ref (`gh workflow run release.yml --ref vX.Y.Z`,
      enforcing `github.ref_type == 'tag'`) so the Sigstore OIDC certificate identity stays
      `https://github.com/cur8s/gitops/.github/workflows/release.yml@refs/tags/v...`.
    - The `dry_run` boolean input defaults to true and runs the read-only rehearsal on a branch.
      A tagged staging run will exercise write access and OIDC.
- **Concurrency and runner:** Per-version concurrency that never cancels an in-progress
  publication; runs on pinned `ubuntu-24.04` (`linux/amd64`).
- **Pre-publish upgrade gate:** Runs `mise run verify:upgrade` on x86_64 and ARM64 against the
  tagged commit in the release run. Both use the tagged commit's baseline pin. The release
  preflight checks that it matches the highest published stable version below the release tag.
  Skip the test with an explicit reason for an initial release. A baseline lookup or validation
  failure fails the gate.
- **Publication jobs:** After the upgrade gate, three dependent jobs support recovery through
  GitHub Actions' "Re-run failed jobs". Each job has the permissions it needs. See
  [Publishing releases](../../../docs/architecture/04-publishing-releases.md).
  1. `publish-oci` (`contents: read`, `packages: write`): verifies the release tag, logs in to
     `ghcr.io` with `GITHUB_TOKEN`, and publishes or verifies the existing OCI artifact. Passes
     the tested and verified digest to downstream jobs.
  2. `sign-oci` (`contents: read`, `packages: write`, `id-token: write`): runs new
     `mise run release:sign:oci` (OIDC-only in CI with pinned `cosign` in `mise.toml` so no
     personal email is logged in Rekor). Signs the verified digest and checks the signature against
     the GitHub Actions issuer and workflow tag URI identity.
  3. `publish-gh` (`contents: write`, `packages: read`, `id-token: write`): signs the tagged
     `install.yaml` with `cosign sign-blob` using the same workflow identity. Stages both the
     manifest and `install.yaml.sigstore.json` on a draft GitHub Release, verifies the contents,
     and publishes the draft.
- **Recovery:** A rerun verifies any existing OCI artifact, signature, draft, or published release
  against the expected digest, identity, and bytes. It resumes from matching state, uploads missing
  draft assets, and fails on mismatches. Published versions remain immutable.
- **Local/CI task parity:**
  - Keep `release:publish:gh` usable locally without requiring an OCI signature. The workflow
    enforces `sign-oci` before `publish-gh` and publishes the bundle with the manifest.
  - Preserve the tagged-payload `verify:install` checks in both publication stages and reuse the
    existing task and helper logic for digest, annotation, and asset verification.

### GitHub Actions conventions and maintenance

- **Action pinning and updates:** Generate `.github/workflows/actions.lock` with `gh actions-lock`
  to pin action dependencies to exact Git commits. Dependabot checks `github-actions` weekly and
  proposes workflow and lockfile updates together. For a manual version bump, edit the workflow
  reference and regenerate the lockfile.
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
