# Install and operate

Use this guide to bootstrap, inspect, upgrade, and recover the Cur8s `gitops` package on a
Kubernetes cluster. See [Bootstrap](../architecture/05-bootstrap.md) for the lifecycle model and
[Release artifacts](../architecture/03-release-artifacts.md) for what each release ships.

## Prerequisites

- `kubectl` configured for the target cluster with cluster-admin permissions (required for Flux
  CRDs, ClusterRoles, and the `flux-system` namespace).
- A consuming GitOps repository where you declare your cluster's `OCIRepository` and
  self-management `Kustomization`.

### Kubernetes compatibility

Upstream Flux owns the Kubernetes compatibility range: Flux `v2.10.1` supports Kubernetes `1.35`
(`>= 1.35.2`), `1.36` (`>= 1.36.1`), and `1.37` (`>= 1.37.0`) (see the
[Flux v2.10.0 release notes](https://github.com/fluxcd/flux2/releases/tag/v2.10.0)).

Cur8s's automated verification tests one explicit minor at a time—the current Kubernetes GA N-1
minor (**`1.36`**, pinned to the latest reviewed patch via `KUBERNETES_VERSION` in
[`mise.toml`](../../mise.toml)). That verifies API-server and controller behavior within Flux's
range without narrowing upstream compatibility.

## Bootstrap a cluster

Public pulls from `ghcr.io/cur8s/gitops` require no pre-existing registry secrets. Bootstrap runs
in two applies so Flux's CRDs are established before creating Flux custom resources.

### 1. Install the static controller manifests

Apply the target release's `install.yaml` with server-side apply (required for the large Flux
CRDs):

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

Apply the manifest after step 2 succeeds:

```sh
kubectl apply -f flux-self-management.yaml
```

### 4. Verify the handoff

Wait for both resources to report `Ready`:

```sh
kubectl -n flux-system wait ocirepository/gitops --for=condition=Ready --timeout=5m
kubectl -n flux-system wait kustomization/gitops --for=condition=Ready --timeout=5m
```

Expected result: both commands exit `0`, and `install.yaml` is no longer involved in normal
operation.

## Check steady-state operation

Inspect reconciled revision, OCI annotations, and controller health at any time:

```sh
kubectl -n flux-system get ocirepository/gitops kustomization/gitops deploy
kubectl -n flux-system get ocirepository/gitops -o jsonpath='{.status.artifact.metadata}'; echo
```

Expected result: `OCIRepository/gitops` and `Kustomization/gitops` report `Ready=True`, all three
controller Deployments are `Available`, and the metadata shows the expected `cur8s.io/version` and
`cur8s.io/upstream-version`.

## Upgrade the package

Upgrading only changes the version selected by your cluster's `OCIRepository`—never re-run
`install.yaml` for ordinary upgrades.

1. Update `spec.ref.tag` (and `spec.ref.digest` if pinned) on `OCIRepository/gitops` in your
   consuming repository to the target release tag.
2. Apply or reconcile that change through your GitOps workflow (or trigger immediately with
   `flux -n flux-system reconcile kustomization gitops --with-source`).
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
schemas or stored API versions. If an upgrade introduces a defect, roll forward to a new immutable
patch release (or re-bootstrap with the declared release's `install.yaml` if Flux cannot reconcile
itself).

## Recover an unavailable engine

If Flux becomes unavailable and cannot reconcile itself, repeat the bootstrap steps using the
version already declared in your consuming repository:

1. Reapply the matching release's `install.yaml` with server-side apply and `--force-conflicts`
   (required so `kubectl` can reclaim fields owned by `kustomize-controller` until Flux resumes):

   ```sh
   kubectl apply --server-side --force-conflicts -f \
     https://github.com/cur8s/gitops/releases/download/v0.1.0/install.yaml
   ```

2. Wait for Flux CRDs to be `Established` and controller Deployments `Available` (Bootstrap
   step 2).
3. Reapply your consuming repository's self-management manifest (Bootstrap step 3).
4. Verify convergence (Bootstrap step 4).

Expected result: all three controller Deployments are `Available`, `OCIRepository/gitops` and
`Kustomization/gitops` are `Ready`, and Flux reconciles the declared artifact cleanly.

For local disposable-cluster testing in this repository, see
[Local development](01-local-development.md).
