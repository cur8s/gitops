# Install and operate

Use this guide to bootstrap, inspect, upgrade, and recover the Cur8s `gitops` package on a
Kubernetes cluster. See [Bootstrap](../architecture/05-bootstrap.md) for the lifecycle model and
[Release artifacts](../architecture/03-release-artifacts.md) for what each release ships.

## Prerequisites

- `kubectl` configured for the target cluster with cluster-admin permissions (required for Flux
  CRDs, ClusterRoles, and the `flux-system` namespace).
- A consuming GitOps repository where you declare your cluster's `OCIRepository` and
  self-management `Kustomization`.
- The `flux` CLI if you want to trigger reconciliation immediately during an upgrade.

### Kubernetes compatibility

Find the bundled Flux version in the notes for your
[Cur8s release](https://github.com/cur8s/gitops/releases). Check the Kubernetes compatibility
section in the [upstream Flux release notes](https://github.com/fluxcd/flux2/releases). If a patch
release omits the compatibility table, consult the feature release notes for the same Flux minor.

Cur8s verifies one Kubernetes minor at a time. `KUBERNETES_VERSION` in
[`mise.toml`](../../mise.toml) gives the exact test runtime. To find the tested version for a
published package, read that file at the package's Git tag.

## Bootstrap a cluster

Public pulls from `ghcr.io/cur8s/gitops` require no pre-existing registry secrets. Bootstrap runs
in two applies so Flux's CRDs are established before creating Flux custom resources.

### 1. Install the static controller manifests

Choose a published Cur8s release. Replace `vX.Y.Z` with its tag here and in the self-management
manifest below. Apply its `install.yaml` with server-side apply to handle the large Flux CRDs.

```sh
release_tag='vX.Y.Z'
kubectl apply --server-side -f \
  "https://github.com/cur8s/gitops/releases/download/${release_tag}/install.yaml"
```

### 2. Wait for CRDs and controllers

Wait until all Flux CRDs report `Established` and all three controller Deployments report
`Available`:

```sh
kubectl wait crd -l app.kubernetes.io/part-of=flux \
  --for=condition=Established --timeout=2m
kubectl -n flux-system wait deploy --all \
  --for=condition=Available --timeout=3m
```

Expected result: both commands exit `0`, confirming `source-controller`, `kustomize-controller`,
and `notification-controller` are ready.

### 3. Apply your self-management resources

Commit a self-management manifest (for example, `flux-self-management.yaml`) in your consuming
GitOps repository, setting `spec.ref.tag` to the exact `v`-prefixed tag you bootstrapped in step 1:

```yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: OCIRepository
metadata:
  name: gitops
  namespace: flux-system
spec:
  interval: 10m
  url: oci://ghcr.io/cur8s/gitops
  ref:
    tag: "vX.Y.Z"
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: gitops
  namespace: flux-system
  annotations:
    cur8s.io/docs: https://github.com/cur8s/gitops
    cur8s.io/upstream-source: https://github.com/fluxcd/flux2
spec:
  interval: 10m
  # Cur8s phase-directory convention (deploy/ holds the installation manifests).
  path: ./deploy
  prune: true
  wait: true
  sourceRef:
    kind: OCIRepository
    name: gitops
```

For a digest pin, set `spec.ref.digest` to the OCI manifest digest from the same release's notes.
Flux gives the digest precedence over the tag. See
[Release artifacts](../architecture/03-release-artifacts.md) for how to read the selected revision.

For a private mirror or authenticated registry, point `spec.url` at your mirror and add either
`secretRef` (referencing a `kubernetes.io/dockerconfigjson` Secret in `flux-system`) or a cloud
workload-identity `provider` (`aws`, `azure`, or `gcp`) to `OCIRepository.spec`:

```yaml
spec:
  interval: 10m
  url: oci://registry.example.com/cur8s/gitops
  secretRef:
    name: oci-registry-auth
  ref:
    tag: "vX.Y.Z"
```

Apply the manifest after step 2 succeeds:

```sh
kubectl apply -f flux-self-management.yaml
```

### 4. Verify the handoff

Wait for Flux to fetch and apply the package and for the controller rollouts to finish.

```sh
kubectl -n flux-system wait ocirepository/gitops --for=condition=Ready --timeout=5m
kubectl -n flux-system wait kustomization/gitops --for=condition=Ready --timeout=5m
kubectl -n flux-system get ocirepository/gitops -o jsonpath='{.status.artifact.revision}{"\n"}'
kubectl -n flux-system get kustomization/gitops -o jsonpath='{.status.lastAppliedRevision}{"\n"}'
kubectl -n flux-system rollout status --timeout=3m \
  deployment/source-controller deployment/kustomize-controller deployment/notification-controller
```

Confirm that both revisions equal the expected `vX.Y.Z@sha256:…` for a tag, or `sha256:…` for a
digest pin, using the OCI manifest digest from the release notes. The handoff is complete when
both revisions match and the readiness and rollout checks succeed.

## Check steady-state operation

Inspect reconciled revision, OCI annotations, and controller health at any time:

```sh
kubectl -n flux-system get ocirepository/gitops kustomization/gitops
kubectl -n flux-system get deployments
kubectl -n flux-system get ocirepository/gitops -o jsonpath='{.status.artifact.metadata}{"\n"}'
```

Expected result: `OCIRepository/gitops` and `Kustomization/gitops` report `Ready=True`, all three
controller Deployments are `Available`, and the metadata shows the expected `cur8s.io/version` and
`cur8s.io/upstream-version`.

## Upgrade the package

For ordinary upgrades, change the release selected by your cluster's `OCIRepository`.

1. In your consuming repository, set `spec.ref.tag` to the target release tag. If you pin a
   digest, update `spec.ref.digest` to the target release's OCI manifest digest as well.
2. Apply the updated manifest or reconcile the GitOps workflow that manages `OCIRepository/gitops`
   so the new reference is live. After that change lands, you can request an immediate reconcile.

   ```sh
   flux -n flux-system reconcile kustomization gitops --with-source --timeout=5m
   ```

3. [Verify the handoff](#4-verify-the-handoff) against the target release. If either revision
   still shows the old digest, wait for reconciliation and check again.

### Rollback policy

Downgrading across Flux versions is unsupported because Kubernetes does not safely downgrade CRD
schemas or stored API versions. If an upgrade introduces a defect, roll forward to a new immutable
patch release (or re-bootstrap with the declared release's `install.yaml` if Flux cannot reconcile
itself).

## Recover an unavailable engine

If Flux becomes unavailable and cannot reconcile itself, repeat the bootstrap steps using the
version already declared in your consuming repository:

1. Set `release_tag` to the package tag that matches the declared tag or pinned digest. Reapply
   its `install.yaml` with server-side apply and `--force-conflicts` so `kubectl` can reclaim
   fields owned by `kustomize-controller` until Flux resumes.

   ```sh
   release_tag='vX.Y.Z'
   kubectl apply --server-side --force-conflicts -f \
     "https://github.com/cur8s/gitops/releases/download/${release_tag}/install.yaml"
   ```

2. Wait for Flux CRDs to be `Established` and controller Deployments `Available` (Bootstrap
   step 2).
3. Reapply your consuming repository's self-management manifest (Bootstrap step 3).
4. [Verify the handoff](#4-verify-the-handoff) against the declared release.

Expected result: all three controller Deployments are `Available`, `OCIRepository/gitops` and
`Kustomization/gitops` are `Ready`, and Flux reconciles the declared artifact cleanly.

For local disposable-cluster testing in this repository, see
[Local development](01-local-development.md).
