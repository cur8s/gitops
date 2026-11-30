# Pipeline overview

This repository turns upstream Flux into a reviewed, immutable OCI artifact and matching bootstrap
manifest through a four-stage pipeline: **fetch upstream, transform, verify, and release**. Every
stage has a dedicated home in the repository and a clear boundary so routine builds stay offline,
reviewers see the exact YAML that ships, and published artifacts match what passed verification.

```mermaid
flowchart LR
    F["1. Fetch upstream<br/>upstream/"] --> T["2. Transform<br/>src/ → rendered/"]
    T --> V["3. Verify<br/>test/ + k3d"]
    V --> R["4. Release<br/>Git, GHCR, GitHub"]
```

| Stage | Repository paths | Key architectural decision |
| --- | --- | --- |
| 1. Fetch upstream | [`upstream/`](../../upstream/README.md) | Capture upstream manifests explicitly and commit the snapshot in Git so routine builds never silently drift when upstream changes. |
| 2. Transform | [`src/`](../../src/README.md) → [`rendered/deploy/flux.yaml`](../../rendered/deploy/flux.yaml) | Apply authored overlays to the captured snapshot to produce final static YAML in a disposable `rendered/` tree, committed so reviewers inspect the exact bytes that will ship. |
| 3. Verify | [`test/`](../../test/README.md) | Prove both zero build drift and live cluster behavior on a disposable, version-pinned k3d cluster using test fixtures kept outside `src/` and `rendered/`. |
| 4. Release | [`.mise/tasks/`](../../.mise/README.md) & [`scripts/`](../../scripts/README.md) | Package `rendered/` deterministically and publish monotonically across Git, GHCR, and GitHub Releases so the locally tested OCI digest matches what ships. |

[`mise.toml`](../../mise.toml) and [`mise.lock`](../../mise.lock) tie all four stages together in
two ways. First, they pin every version (`UPSTREAM_VERSION`, `COMPONENT_VERSION`,
`KUBERNETES_VERSION`) and checksum-lock every tool (`flux2`, `kustomize`, `kubectl`, `k3d`, `oras`)
so any laptop or CI runner produces identical bytes. Second, `mise` provides the runner-agnostic
task interface under `.mise/tasks/` so local development and automated workflows execute the exact
same pipeline.

Once a release is published, consuming clusters bootstrap once from `install.yaml` and reconcile
continuously from the OCI artifact ([Bootstrap and self-management](05-bootstrap-and-self-management.md)).
Continue to [Fetch and render](01-fetch-and-render.md) for how upstream Flux manifests are captured
and transformed.
