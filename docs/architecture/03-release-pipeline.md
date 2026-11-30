# Release pipeline

Publishing a release packages the verified `rendered/` tree reproducibly and distributes it across
three external systems—Git, GHCR, and GitHub Releases—without rebuilding or mutating an
already-published version. All preflight checks, verification, and publication logic live in
runner-agnostic `mise` tasks so local laptops and GitHub Actions execute the exact same sequence.

## Reproducible OCI packaging

To guarantee that pushing `rendered/` to a disposable local k3d registry during `verify:run`
produces the **exact same `sha256` OCI manifest digest** as publishing to
`ghcr.io/cur8s/gitops:vX.Y.Z`, [`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) fixes three
inputs that would otherwise vary across machines or checkout modes:

1. **Normalized timestamps:** `flux push artifact --reproducible` normalizes tar entry timestamps
   and `org.opencontainers.image.created`.
2. **Canonical source URL:** `--source` always uses `COMPONENT_SOURCE` from
   [`mise.toml`](../../mise.toml) instead of a machine-local Git remote (SSH vs. HTTPS).
3. **Canonical revision string:** For a tagged release commit, `--revision` always resolves to
   `vX.Y.Z@sha1:<commit>` whether checked out on a branch or a detached tag.

Mutable development tags (`dev`, `verify`) are pushed only to disposable local k3d registries.
Production releases always target `CUR8S_REGISTRY` at an immutable `vX.Y.Z` tag.

## Core release invariants

- **Monotonic immutability:** Once `vX.Y.Z` exists in Git, GHCR, or GitHub Releases, it is never
  moved, force-pushed, or overwritten. Defects found after publishing roll forward in a new patch
  release.
- **Tested equals published:** The OCI manifest digest pushed to GHCR must equal the digest
  reconciled by Flux during `verify:run`, and the `install.yaml` asset downloaded back from GitHub
  Releases must match `rendered/deploy/flux.yaml` byte-for-byte.
- **Single-system stages:** Each task writes to at most one external system and verifies the
  preceding stage's remote state before acting.

## Four-stage release sequence

```mermaid
flowchart LR
    C["1. release:cut (local commit & tag)"] --> G["2. release:publish:git (origin branch & tag)"]
    G --> O["3. release:publish:oci (GHCR artifact)"]
    O --> H["4. release:publish:gh (GitHub Release + install.yaml)"]
```

| Stage | System owned | Preconditions | Write & post-check |
| --- | --- | --- | --- |
| [`release:cut`](../../.mise/tasks/release/cut) | Local Git | Valid `MAJOR.MINOR.PATCH`, tag absent locally and on `origin`, only `mise.toml` (or nothing) dirty, full `verify:run` passes. | Commits `mise.toml` (if changed) and creates local annotated tag `vX.Y.Z` without pushing. |
| [`release:publish:git`](../../.mise/tasks/release/publish/git) | Git remote (`origin`) | Clean tree at local tag `vX.Y.Z`, tag absent on `origin`, Git push auth verified. | Atomically pushes the release commit and tag `vX.Y.Z` to `origin`. |
| [`release:publish:oci`](../../.mise/tasks/release/publish/oci) | GHCR (`CUR8S_REGISTRY`) | Clean checkout of `vX.Y.Z` matching `origin`, registry auth verified, tag absent in GHCR. | Runs `verify:run` to capture `tested_digest`, pushes reproducibly to `:vX.Y.Z`, and verifies remote digest equals `tested_digest` with expected annotations via `oras`. |
| [`release:publish:gh`](../../.mise/tasks/release/publish/gh) | GitHub Releases | Clean checkout of `vX.Y.Z` matching `origin`, `gh` auth verified, GHCR `:vX.Y.Z` present with matching revision and annotations, release absent. | Creates release `vX.Y.Z` attaching `rendered/deploy/flux.yaml` as `install.yaml` (recording OCI digest and SHA-256 in release notes), then downloads `install.yaml` to verify a byte-for-byte match. |

Each publish stage's credentials can be checked ahead of time with `auth:check:git`,
`auth:check:oci`, and `auth:check:gh`.

## Partial-failure recovery

Splitting publication into single-system stages with remote preconditions makes recovery
straightforward:

- **Failed before writing** (expired credentials, transient network error, failed verification):
  fix the underlying cause and re-run only the failed stage. Each task re-verifies the preceding
  stage's remote state before writing.
- **Defect discovered after writing to an external channel:** never delete, retag, or overwrite the
  published version. Fix the issue on `main` and cut a new patch release.

For the step-by-step release commands and channel inspection tasks (`release:status`), see
[Local development](../how-to/00-local-development.md#cut-and-publish-a-release).
