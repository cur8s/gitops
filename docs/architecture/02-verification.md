# Verification

Static review and schema linters are not enough—this repository verifies every change against a
live Kubernetes cluster before a release is cut. Tests run inside a disposable k3d cluster with a
throwaway OCI registry and a repo-local kubeconfig, keeping verification isolated from any external
cluster.

```mermaid
flowchart LR
    M["rendered/deploy/flux.yaml"] --> K["Pinned k3d cluster<br/>+ local OCI registry"]
    K --> R(["verify:run<br/>bootstrap & self-manage"])
    K --> U(["verify:upgrade<br/>upgrade & recovery"])
```

Verification is split into two live-cluster tasks, neither of which modifies `upstream/` or
`rendered/`:

- **[`verify:run`](../../.mise/tasks/verify/run)** tests a fresh install: it runs Flux's preflight
  check, bootstraps `rendered/deploy/flux.yaml`, pushes the artifact to the local registry, and
  applies [`test/sync.yaml`](../../test/sync.yaml) to confirm Flux reconciles itself at the exact
  pushed OCI digest.
- **[`verify:upgrade`](../../.mise/tasks/verify/upgrade)** tests upgrades and recovery: it
  bootstraps the previous release tag, upgrades in place through the local registry without pruning
  live controllers, and reapplies `rendered/deploy/flux.yaml` with server-side apply to confirm
  bootstrap recovery.

Passing runs delete the verify cluster automatically; failed runs preserve it for debugging until
[`verify:clean`](../../.mise/tasks/verify/clean) removes it.

`KUBERNETES_VERSION` in [`mise.toml`](../../mise.toml) pins both `kubectl` and the k3s cluster
image to the latest reviewed patch of the Kubernetes GA N-1 minor. Upstream Flux owns the broader
Kubernetes compatibility range—testing against that single live target proves API-server
compatibility without claiming coverage of Flux downgrades (unsupported), multi-hop upgrade
matrices, or consumer-specific cluster integrations.

For verification commands and advancing the pinned Kubernetes version, see
[Local development](../how-to/00-local-development.md). Continue to
[Release artifacts](03-release-artifacts.md) for what each release ships and how it is identified.
