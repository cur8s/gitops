# Install and operate

> [!NOTE]
> Use this guide to bootstrap, verify, upgrade, and recover the Cur8s `gitops` package on a
> Kubernetes cluster.

Read [Constrained Flux installation](../product/02-constrained-flux-installation.md) for controller
selection, source recommendations, and the Notification Controller contract. Read
[Pre-rendered manifests](../product/01-pre-rendered-manifests.md) for the reconciliation model, and
[Publication and self-management](../architecture/03-publication-and-self-management.md) for the
release contract and self-management boundary.

## Prerequisites and compatibility

- `kubectl` configured for the target cluster with cluster-admin permissions (required to install
  Flux CRDs, ClusterRoles, and the `flux-system` namespace).
- A consuming GitOps repository where you declare your cluster's `OCIRepository` and
  self-management `Kustomization`.
- Each release ships two matching distribution forms built from the same rendered controller
  manifests, tagged with an independent `v`-prefixed SemVer (`vX.Y.Z`, for example `v0.1.0`):
  1. An immutable OCI artifact (`oci://ghcr.io/cur8s/gitops:<tag>`) for steady-state
     reconciliation.
  2. A static bootstrap manifest (`install.yaml`) attached to the matching GitHub Release, used
     only for initial bootstrap or recovery.

Upstream Flux versions are recorded separately in OCI annotations (`cur8s.io/upstream-version`,
`cur8s.io/upstream-source`) and surfaced in-cluster on `OCIRepository.status.artifact.metadata`;
see [Version identity and immutable publication](../architecture/03-publication-and-self-management.md#version-identity-and-immutable-publication).

### Kubernetes compatibility

Upstream Flux owns the Kubernetes compatibility contract: this package is expected to work on every
Kubernetes version supported by the pinned Flux release. Flux `v2.10.1` supports Kubernetes `1.35`
(`>= 1.35.2`), `1.36` (`>= 1.36.1`), and `1.37` (`>= 1.37.0`) (see the
[Flux v2.10.0 release notes](https://github.com/fluxcd/flux2/releases/tag/v2.10.0)).

Cur8s' automated end-to-end verification tests one explicit Kubernetes minor at a time: the current
Kubernetes GA N-1 minor (**`1.36`**, pinned to the latest reviewed GA patch via
`KUBERNETES_VERSION` in [`mise.toml`](../../mise.toml)). That single target verifies API-server and
controller behavior within Flux's supported range; it does not narrow Flux's upstream compatibility
range.

## Bootstrap a cluster

The package comes up on a bare cluster with zero pre-existing secrets when pulling from the public
`ghcr.io/cur8s/gitops` registry. Its controller images pull anonymously from `ghcr.io`, and no Flux
`ServiceAccount` references an `imagePullSecret`.

Bootstrap runs in two separate apply operations because Flux CRDs must be established before Flux
custom resources are created.

### 1. Install the static controller manifest

Apply the target release's static bootstrap manifest using server-side apply (required for the
large Flux CRDs):

```sh
kubectl apply --server-side -f \
  https://github.com/cur8s/gitops/releases/download/v0.1.0/install.yaml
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

Expected result: both wait commands exit `0`, confirming that `source-controller`,
`kustomize-controller`, and `notification-controller` are running and ready to accept Flux
resources.

### 3. Apply consumer-owned self-management resources

Your consuming repository owns both the `OCIRepository` (source location, version, credentials) and
the self-management `Kustomization` (how Flux reconciles its own installation). The Cur8s `gitops`
package does not ship a `sync.yaml` manifest.

Commit a self-management manifest in your consuming repository (for example,
`flux-self-management.yaml`), setting `spec.ref.tag` to the exact `v`-prefixed SemVer tag you
bootstrapped in step 1:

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
    # Cur8s SemVer package tag (vMAJOR.MINOR.PATCH).
    # Optionally add `digest: sha256:...` (from the GitHub Release notes) to pin the exact digest.
    tag: "v0.1.0"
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
    tag: "v0.1.0"
```

Apply your manifest after step 2 succeeds:

```sh
kubectl apply -f flux-self-management.yaml
```

### 4. Verify the handoff

Wait for both self-management resources to report `Ready`:

```sh
kubectl -n flux-system wait ocirepository/gitops --for=condition=Ready --timeout=5m
kubectl -n flux-system wait kustomization/gitops --for=condition=Ready --timeout=5m
```

Expected result: both wait commands exit `0`, and `install.yaml` is no longer involved in normal
operation.

## Check steady-state operation

Once self-management is active, Flux continuously reconciles its own installation from the OCI
artifact declared in your consuming repository (see
[Operation and recovery after the handoff](../architecture/03-publication-and-self-management.md#operation-and-recovery-after-the-handoff)).
Inspect the reconciled revision, OCI metadata, and controller health at any time:

```sh
kubectl -n flux-system get ocirepository/gitops kustomization/gitops deploy
kubectl -n flux-system get ocirepository/gitops -o jsonpath='{.status.artifact.metadata}'; echo
```

Expected result: `OCIRepository/gitops` and `Kustomization/gitops` report `Ready=True`, all three
controller Deployments are `Available`, and the metadata shows the expected `cur8s.io/version` and
`cur8s.io/upstream-version`.

## Upgrade the package

Upgrading consists only of changing the version selected by your consuming repository's
`OCIRepository`. Do not use `install.yaml` for ordinary upgrades.

1. Update `spec.ref.tag` (and `spec.ref.digest` if pinned) on `OCIRepository/gitops` in your
   consuming repository to the target Cur8s SemVer release.
2. Apply or reconcile that change through your cluster's GitOps workflow (or trigger immediately
   with `flux -n flux-system reconcile kustomization gitops --with-source`).
3. Verify convergence:

   ```sh
   kubectl -n flux-system wait ocirepository/gitops --for=condition=Ready --timeout=5m
   kubectl -n flux-system wait kustomization/gitops --for=condition=Ready --timeout=5m
   kubectl -n flux-system wait deploy --all --for=condition=Available --timeout=3m
   ```

Expected result: `OCIRepository/gitops` reports the new tag and digest, `Kustomization/gitops`
reports `Ready`, and all three controller Deployments are `Available` at the target version.

### Rollback policy

Downgrading across Flux versions is unsupported because Kubernetes does not safely downgrade CRD
schemas or stored API versions. If an upgrade introduces a defect, recover by **rolling forward**
to a corrected immutable package release (or re-bootstrapping with the declared release's
`install.yaml` if Flux cannot reconcile itself).

## Recover an unavailable engine

If Flux itself becomes unavailable and cannot reconcile its own installation, repeat the two-step
bootstrap sequence using the version already declared in your consuming repository:

1. Reapply the matching version's `install.yaml` with server-side apply and `--force-conflicts`
   (`kustomize-controller` owns SSA fields on the controller Deployments and `ResourceQuota` once
   self-management is active, so recovery must force-take those fields before Flux reclaims them):

   ```sh
   kubectl apply --server-side --force-conflicts -f \
     https://github.com/cur8s/gitops/releases/download/v0.1.0/install.yaml
   ```

2. Wait for the Flux CRDs to be `Established` and controller Deployments `Available` (Bootstrap
   step 2).
3. Reapply your consuming repository's self-management manifest (`OCIRepository` and
   `Kustomization`, Bootstrap step 3).
4. Verify convergence (Bootstrap step 4).

Expected result: all three controller Deployments are `Available`, `OCIRepository/gitops` and
`Kustomization/gitops` are `Ready`, and Flux reconciles the declared artifact without drifting from
the bootstrapped resources.

For local disposable-cluster testing in this repository, see
[Local development](00-local-development.md).
