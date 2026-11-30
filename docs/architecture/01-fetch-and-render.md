# Fetch and render

This repository generates its upstream Flux baseline from the `flux` CLI so controller selection
and manifest structure match the official Flux release. `UPSTREAM_VERSION` in
[`mise.toml`](../../mise.toml) pins both the CLI binary and the exported Flux release.

```mermaid
flowchart LR
    F(["upstream:fetch<br/>flux CLI"]) --> U["upstream/flux.yaml<br/>baseline"]
    U --> R(["build:render<br/>kustomize"])
    S["src/overlays/deploy/<br/>Cur8s overlay"] --> R
    R --> O["rendered/deploy/flux.yaml<br/>final manifests"]
```

When updating Flux, [`upstream:fetch`](../../.mise/tasks/upstream/fetch) runs
`flux install --export` for the three selected controllers in `flux-system`
([Constrained Flux installation](../product/02-constrained-flux-installation.md)) and writes the
output to [`upstream/flux.yaml`](../../upstream/flux.yaml). Committing that file records an offline
snapshot in Git.

To produce the final manifests, [`build:render`](../../.mise/tasks/build/render) wipes `rendered/`
and runs Kustomize against
[`src/overlays/deploy/kustomization.yaml`](../../src/overlays/deploy/kustomization.yaml) to write
[`rendered/deploy/flux.yaml`](../../rendered/deploy/flux.yaml). The overlay is intentionally small:
it adds the `cur8s.io/component: gitops` label to every resource without touching upstream labels,
and preserves FIFO ordering so the namespace and CRDs come before the workloads.

Keep all hand-authored files and READMEs outside `rendered/`, since every build replaces the
directory. Because `rendered/` already matches the OCI artifact's `deploy/flux.yaml` layout,
reviewers can diff the exact YAML in Git and release tasks can publish the directory as-is.

For local rendering commands, see [Local development](../how-to/00-local-development.md). Continue
to [Verification](02-verification.md) for how the rendered YAML is tested before release.
