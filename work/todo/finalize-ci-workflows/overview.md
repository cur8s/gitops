---
title: "Finalize the CI workflows"
summary: "Restore hosted fresh-install verification, then add upgrade coverage and signed release publication."
---

# Finalize the CI workflows

The earlier workflow drafts moved from `.github/` to [sources](sources/.github/workflows/) during
the pre-1.0 work. Maintainers ran verification locally after that move.

The [execution plan](plan.md) builds on hosted fresh-install verification to add upgrade coverage,
rehearse the release workflow, and prove signing and recovery before enabling automatic publication.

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
- **Later upgrade coverage:** Fetch full Git history and tags and set `VERIFY_BASELINE_REF` to the
  highest published stable `vX.Y.Z` release at a different commit. This can be the same version as
  `COMPONENT_TAG` while developing between releases. Skip with an explicit reason when no eligible
  baseline exists. Set the upgrade test trigger when starting that milestone.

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

### `release.yml` (tag publication and keyless signing)

- **Triggers and testing:**
  - After the release rehearsal and staging verification pass, runs on `push` of protected `v*`
    tags that match `COMPONENT_TAG` in [`mise.toml`](../../../mise.toml) and point to a commit on
    `main` with passing CI.
  - Supports `workflow_dispatch`:
    - Real release runs must be invoked against a tag ref (`gh workflow run release.yml --ref vX.Y.Z`,
      enforcing `github.ref_type == 'tag'`) so the Sigstore OIDC certificate identity stays
      `https://github.com/cur8s/gitops/.github/workflows/release.yml@refs/tags/v...`.
    - Includes a `dry_run` boolean input for running a separate read-only `dry-run` job on a branch
      to test checkout, `mise`, GitHub and GHCR read access, and the install and upgrade gates.
      A tagged staging run exercises write access and OIDC.
- **Concurrency and runner:** Per-version concurrency that never cancels an in-progress
  publication; runs on pinned `ubuntu-24.04` (`linux/amd64`).
- **Pre-publish upgrade gate:** Runs `mise run verify:upgrade` from the highest published stable
  version strictly below the tag being released. Skip with an explicit reason if no older release
  exists. For both workflows, published baselines come from non-draft, non-prerelease GitHub
  Releases with stable SemVer tags. A baseline lookup or validation failure fails the gate.
- **Job topology (3 dependent release jobs):** Enables GitHub Actions' "Re-run failed jobs" for
  partial-failure recovery and scopes permissions to least privilege per job, aligned with
  [Publishing releases](../../../docs/architecture/04-publishing-releases.md):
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
