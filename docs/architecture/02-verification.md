# Verification

The release tasks gate cutting a tag, publishing to OCI, and creating the GitHub Release on a
live fresh-install test.
Maintainers run the upgrade and recovery test separately as part of the
[release checklist](../how-to/01-local-development.md#cut-and-publish-a-release). Both tests use a
disposable k3d cluster with a throwaway OCI registry and a repo-local kubeconfig.

```mermaid
flowchart LR
    M["rendered/deploy/flux.yaml<br/>final manifests"] --> K["Pinned k3d cluster<br/>+ local OCI registry"]
    K --> R(["verify:install<br/>bootstrap & self-manage"])
    K --> U(["verify:upgrade<br/>upgrade & recovery"])
```

Verification is split into two live-cluster tasks, neither of which modifies `upstream/` or
`rendered/`:

- **[`verify:install`](../../.mise/tasks/verify/install)** tests a fresh install: it runs Flux's
  preflight check, bootstraps `rendered/deploy/flux.yaml`, pushes the artifact to the local
  registry, and applies [`test/sync.yaml`](../../test/sync.yaml). It confirms Flux reconciles
  itself at the exact pushed OCI digest and all three controller Deployments are available with
  version labels matching `UPSTREAM_TAG`.
- **[`verify:upgrade`](../../.mise/tasks/verify/upgrade)** tests upgrades and recovery—catching
  CRD updates, live controller restarts, and server-side apply field-manager conflicts that a no-op
  fresh install cannot trigger. It bootstraps the release commit pinned in `UPGRADE_BASELINE_REF`
  or an explicit `VERIFY_BASELINE_REF` override, upgrades in place through the local registry
  without pruning controllers, and reapplies `rendered/deploy/flux.yaml` with server-side apply to
  confirm recovery.

Passing runs delete the verify cluster automatically; failed runs preserve it for debugging until
[`verify:clean`](../../.mise/tasks/verify/clean) removes it.

Because upstream Flux supports a range of Kubernetes versions, verification does not try to test
every release combination. Instead, [`mise.toml`](../../mise.toml) pins a single live
target—`KUBERNETES_VERSION`, kept at the latest reviewed patch of the Kubernetes GA N-1 minor—which
drives both `kubectl` and the k3s cluster image. That proves compatibility against a real API
server while leaving Flux downgrades (unsupported), multi-hop upgrade matrices, and
consumer-specific cluster integrations out of scope.

For verification commands and updating the pinned Kubernetes version, see
[Local development](../how-to/01-local-development.md). Continue to
[Release artifacts](03-release-artifacts.md) for what each release ships and how it is identified.
