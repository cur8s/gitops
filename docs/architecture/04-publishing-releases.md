# Publishing releases

A release spans Git, GHCR, and GitHub Releases. Publishing runs in four ordered stages, starting
with a local Git tag. The remote stages each write to one system and refuse to overwrite an
existing release version.

```mermaid
flowchart LR
    C(["1. release:cut<br/>local commit & tag"]) --> G(["2. release:publish:git<br/>push to origin"])
    G --> O(["3. release:publish:oci<br/>push to GHCR"])
    O --> H(["4. release:publish:gh<br/>GitHub Release + install.yaml"])
```

1. **[`release:cut`](../../.mise/tasks/release/cut):** Runs `verify:install`, commits the version
   bump in `mise.toml` if needed, and creates the local `vX.Y.Z` Git tag without pushing.
2. **[`release:publish:git`](../../.mise/tasks/release/publish/git):** Pushes the release commit
   and tag to `origin`.
3. **[`release:publish:oci`](../../.mise/tasks/release/publish/oci):** Checks that clean `HEAD`
   matches the tag on origin. Extracts `rendered/` from that tag with `git archive`, runs
   `verify:install` on the extracted files, and pushes the same files to GHCR at `:vX.Y.Z`.
   It confirms the remote digest and annotations match. Local files ignored by Git are excluded
   from the release payload.
4. **[`release:publish:gh`](../../.mise/tasks/release/publish/gh):** Checks the Git tag again, runs
   `verify:install` on the tagged payload, and compares the tested digest and release annotations
   with the published OCI artifact. After verification passes, it creates the GitHub Release with
   `rendered/deploy/flux.yaml` attached as `install.yaml` and downloads it to confirm a
   byte-for-byte match with the tagged manifest.

Both publication stages compare digests. Pushing to the local k3d registry during `verify:install`
must produce the exact same `sha256` digest as pushing to GHCR.
[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) guarantees that by normalizing file and creation
timestamps and supplying a canonical source URL and tag revision on every push—removing differences
from local Git remotes or branch versus detached-tag checkouts.

When publication is interrupted, check the destination to establish whether its write completed.
A completed write with a failed verification needs a read-only check before the release can
advance. See [Recover an interrupted release](../how-to/01-local-development.md#recover-an-interrupted-release)
for the check for each channel.

For release commands and status checks, see
[Local development](../how-to/01-local-development.md#cut-and-publish-a-release). Continue to
[Bootstrap](05-bootstrap.md) for how clusters consume a published release.
