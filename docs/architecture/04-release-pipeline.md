# Release pipeline

Turning a verified commit into a public release has two failure modes: the OCI artifact pushed to
GHCR can quietly differ from the one just tested locally (because tar timestamps, Git remote URLs,
or branch vs. detached-tag checkouts change the `sha256` digest), and publishing across three
external systems—Git, GHCR, and GitHub Releases—can fail partway through and leave channels out of
sync. All preflight, verification, and publication logic lives in runner-agnostic `mise` tasks so
laptops and GitHub Actions run the exact same pipeline.

To guarantee that `verify:install` pushing to a local k3d registry produces the exact same `sha256`
digest as publishing to `ghcr.io/cur8s/gitops:vX.Y.Z`,
[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) pins the three inputs that otherwise vary across
environments:

- **Timestamps:** `flux push artifact --reproducible` normalizes tar entry timestamps and creation
  time.
- **Source URL:** `--source` always uses `COMPONENT_SOURCE` from [`mise.toml`](../../mise.toml)
  rather than a machine-local Git remote (SSH vs. HTTPS).
- **Revision string:** For a tagged release commit, `--revision` always resolves to
  `vX.Y.Z@sha1:<commit>`, whether checked out on a branch or a detached tag.

Mutable development tags (`dev`, `verify`) go only to disposable local k3d registries; production
releases always target `CUR8S_REGISTRY` at an immutable `vX.Y.Z` tag.

To prevent out-of-sync or mutated releases, publication is split into four ordered stages. Each
stage writes to at most one external system, refuses to overwrite an existing tag, checks the
preceding stage's remote state before acting, and verifies what was published against what was
tested:

```mermaid
flowchart LR
    C["1. release:cut (local commit & tag)"] --> G["2. release:publish:git (origin)"]
    G --> O["3. release:publish:oci (GHCR)"]
    O --> H["4. release:publish:gh (GitHub Release)"]
```

| Stage | System owned | Preconditions | Write and post-check |
| --- | --- | --- | --- |
| [`release:cut`](../../.mise/tasks/release/cut) | Local Git | Valid SemVer, tag absent locally and on `origin`, only `mise.toml` (or nothing) dirty, `verify:install` passes. | Commits `mise.toml` (if changed) and creates local annotated tag `vX.Y.Z` without pushing. |
| [`release:publish:git`](../../.mise/tasks/release/publish/git) | Git remote (`origin`) | Clean tree at local tag `vX.Y.Z`, tag absent on `origin`, Git push auth verified. | Atomically pushes the release commit and tag `vX.Y.Z` to `origin`. |
| [`release:publish:oci`](../../.mise/tasks/release/publish/oci) | GHCR (`CUR8S_REGISTRY`) | Clean checkout of `vX.Y.Z` matching `origin`, registry auth verified, tag absent in GHCR. | Runs `verify:install` to capture `tested_digest`, pushes reproducibly to `:vX.Y.Z`, and verifies remote digest equals `tested_digest` with expected annotations via `oras`. |
| [`release:publish:gh`](../../.mise/tasks/release/publish/gh) | GitHub Releases | Clean checkout of `vX.Y.Z` matching `origin`, `gh` auth verified, GHCR `:vX.Y.Z` present with matching revision and annotations, release absent. | Creates release `vX.Y.Z` attaching `rendered/deploy/flux.yaml` as `install.yaml` (recording OCI digest and SHA-256 in notes), then downloads `install.yaml` to verify a byte-for-byte match. |

Because each stage owns one system and re-checks the previous stage's remote state before writing,
recovering from a failure before write (such as expired credentials or a network error) means
fixing the cause and re-running only the failed stage. If a defect is discovered after writing to
any external channel, never delete, retag, or overwrite the published version—fix it on `main` and
cut a new patch release.

For step-by-step release commands and channel status checks, see
[Local development](../how-to/00-local-development.md#cut-and-publish-a-release). Continue to
[Bootstrap and self-management](05-bootstrap-and-self-management.md) for how consuming clusters
bootstrap and reconcile a published release.
