# Publishing releases

Publishing a verified commit has two failure modes: the OCI artifact pushed to GHCR can end up with
a different `sha256` digest than the one tested locally, and publishing across Git, GHCR, and
GitHub Releases can fail partway through and leave channels out of sync.

To ensure `verify:install` pushing to a local k3d registry produces the exact same `sha256` digest
as publishing to `ghcr.io/cur8s/gitops:vX.Y.Z`, [`scripts/oci/oci.sh`](../../scripts/oci/oci.sh)
fixes the three inputs that otherwise vary across machines and checkout modes:

- **Timestamps:** `flux push artifact --reproducible` normalizes tar entry timestamps and creation
  time.
- **Source URL:** `--source` always uses `COMPONENT_SOURCE` from [`mise.toml`](../../mise.toml)
  rather than a machine-local Git remote (SSH vs. HTTPS).
- **Revision string:** For a tagged release commit, `--revision` always resolves to
  `vX.Y.Z@sha1:<commit>`, whether checked out on a branch or a detached tag.

Mutable development tags (`dev`, `verify`) go only to local k3d registries; production releases
always target `CUR8S_REGISTRY` at an immutable `vX.Y.Z` tag.

To prevent out-of-sync or overwritten releases, publication runs as four ordered stages. Each stage
owns one system, refuses to overwrite an existing tag, verifies the preceding stage's remote state
before writing, and checks its published output afterward:

```mermaid
flowchart LR
    C(["1. release:cut<br/>local commit & tag"]) --> G(["2. release:publish:git<br/>push to origin"])
    G --> O(["3. release:publish:oci<br/>push to GHCR"])
    O --> H(["4. release:publish:gh<br/>GitHub Release + install.yaml"])
```

1. **[`release:cut`](../../.mise/tasks/release/cut) (local Git):** Validates SemVer and tag
   absence, runs `verify:install`, commits `mise.toml` if bumped, and creates the local annotated
   tag `vX.Y.Z` without pushing.
2. **[`release:publish:git`](../../.mise/tasks/release/publish/git) (`origin`):** Verifies Git push
   auth and tag absence on `origin`, then pushes the release commit and tag atomically.
3. **[`release:publish:oci`](../../.mise/tasks/release/publish/oci) (GHCR):** Confirms the `vX.Y.Z`
   tag matches `origin` and is absent in GHCR, runs `verify:install` to record the tested digest,
   pushes reproducibly to `:vX.Y.Z`, and verifies via `oras` that the remote digest and annotations
   match.
4. **[`release:publish:gh`](../../.mise/tasks/release/publish/gh) (GitHub Releases):** Confirms
   GHCR `:vX.Y.Z` already exists for `HEAD` and the GitHub Release is absent, creates release
   `vX.Y.Z` with `rendered/deploy/flux.yaml` attached as `install.yaml` (recording the OCI digest
   and SHA-256 in the notes), and downloads `install.yaml` to verify a byte-for-byte match.

Because each stage owns one system and re-checks the prior stage before writing, recovering from a
failure before write (such as expired credentials or a network error) means fixing the cause and
re-running only that stage. If a defect is found after writing to any external channel, never
delete, retag, or overwrite the published version—fix it on `main` and cut a new patch release.

For step-by-step release commands and channel status checks, see
[Local development](../how-to/00-local-development.md#cut-and-publish-a-release). Continue to
[Bootstrap and self-management](05-bootstrap-and-self-management.md) for how consuming clusters
bootstrap and reconcile a published release.
