# Publishing releases

A release spans three external systems—Git, GHCR, and GitHub Releases. Rather than updating all
three in one script that could fail halfway, publishing runs in four ordered stages. Each stage
writes to a single system, refuses to overwrite an existing tag, verifies the prior stage before
writing, and checks its own output afterward.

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
3. **[`release:publish:oci`](../../.mise/tasks/release/publish/oci):** Runs `verify:install` to
   capture the tested OCI digest, pushes `rendered/` to GHCR at `:vX.Y.Z`, and confirms the remote
   digest and annotations match.
4. **[`release:publish:gh`](../../.mise/tasks/release/publish/gh):** Creates the GitHub Release
   with `rendered/deploy/flux.yaml` attached as `install.yaml` and downloads it to confirm a
   byte-for-byte match.

For stage 3 to compare digests reliably, pushing to the local k3d registry during `verify:install`
must produce the exact same `sha256` digest as pushing to GHCR.
[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) guarantees that by normalizing file and creation
timestamps and supplying a canonical source URL and tag revision on every push—removing differences
from local Git remotes or branch versus detached-tag checkouts.

Single-system stages also keep recovery simple. If a step fails before writing (for example, due to
expired credentials or a network error), fix the cause and re-run just that step. If a defect turns
up after anything has been published externally, never delete or overwrite the version—fix it on
`main` and cut a new patch release.

For release commands and status checks, see
[Local development](../how-to/00-local-development.md#cut-and-publish-a-release). Continue to
[Bootstrap and self-management](05-bootstrap-and-self-management.md) for how clusters consume a
published release.
