# Bootstrap

This package ships only the static Flux installation—the source, kustomize, and notification
controllers. Everything specific to a cluster—where to fetch the package, which version to run,
registry credentials, and what else gets reconciled—lives in the cluster's own GitOps repository.
Keeping those details out of the package means the same release works unchanged from `ghcr.io`, a
private mirror, or a local registry. Pulling from public `ghcr.io` requires no pre-existing
registry secrets or `imagePullSecret`s on Flux's ServiceAccounts, while private mirrors attach
credentials on the cluster's `OCIRepository`.

Because Flux cannot reconcile itself before its CRDs and controllers exist, each release ships the
exact same manifests in two forms: a static `install.yaml` on GitHub Releases for bootstrap and
recovery, and an immutable OCI artifact for steady-state reconciliation.

```mermaid
sequenceDiagram
    participant Op as Operator
    participant K8s as Kubernetes API
    participant Flux as Flux controllers
    participant OCI as OCI registry

    Note over Op,Flux: Bootstrap (one-time, or recovery)
    Op->>K8s: 1. Apply install.yaml (GitHub Release)
    K8s-->>Flux: Create flux-system, CRDs, and 3 controllers
    Op->>K8s: 2. Wait for CRDs Established and controllers Available
    Op->>K8s: 3. Apply OCIRepository and self-management Kustomization

    Note over K8s,OCI: Steady state (install.yaml no longer used)
    loop Continuous reconciliation and upgrades
        Flux->>OCI: Pull declared release artifact (vX.Y.Z)
        Flux->>K8s: Reconcile itself (./deploy) and cluster workloads
    end
```

Whether run by hand or by automation, the lifecycle follows three stages:

1. **Bootstrap:** Apply `install.yaml` to create `flux-system`, Flux's CRDs, and the three
   controllers. Wait until the CRDs report `Established` and the controllers report `Available`,
   then apply the cluster's `OCIRepository` and self-management `Kustomization` (`path: ./deploy`,
   with pruning and health checks enabled).
2. **Self-management and upgrades:** Once those resources reconcile, `install.yaml` is out of the
   loop. Flux continuously reconciles its own installation from the OCI artifact, and upgrades
   happen strictly by updating the version in the cluster's `OCIRepository`—never by re-running
   `install.yaml`.
3. **Recovery:** If Flux becomes unavailable and cannot reconcile itself, reapplying the declared
   release's `install.yaml` with server-side apply brings the controllers back so Flux can reclaim
   self-management. Because `install.yaml` and the OCI artifact contain identical bytes, recovery
   never introduces drift.

For operator commands covering bootstrap, inspection, upgrades, and recovery, see
[Install and operate](../how-to/01-install-and-operate.md).
