# Architecture overview

The Cur8s `gitops` package (`ghcr.io/cur8s/gitops`) delivers a pre-rendered, constrained Flux
installation—the source, kustomize, and notification controllers—under an independent Semantic
Version. Its runtime design separates **what this package ships** (the static controller
installation) from **what each consuming cluster owns** (where to fetch it, which version to run,
and everything built on top of it).

## Ownership boundary

Cluster-specific coordinates, version choices, and registry credentials stay outside the package.
The same published release therefore reconciles identically from `ghcr.io`, a private mirror, or a
local registry without rebuilding.

| Responsibility | Owner | Mechanism |
| --- | --- | --- |
| Constrained Flux controller installation | `gitops` package | Static manifests shipped identically as `install.yaml` and OCI `deploy/flux.yaml` |
| Artifact source, version pin, and credentials | Consuming cluster | Cluster's `OCIRepository` |
| Self-management reconciliation | Consuming cluster | Cluster's `Kustomization` targeting `./deploy` |
| Additional packages, ordering, and environment values | Consuming cluster | Cluster's GitOps repository (`OCIRepository`, `Kustomization`, ConfigMaps/Secrets) |

## Bootstrap, self-management, and recovery

Flux cannot reconcile itself before its CRDs and controllers exist. Each release ships the exact
same rendered controller installation in two forms: a static `install.yaml` asset on GitHub
Releases for bootstrap and recovery, and an immutable OCI artifact for steady-state reconciliation.

```mermaid
flowchart LR
    subgraph Release["Published release (identical bytes)"]
        I["install.yaml (GitHub Release)"]
        O["OCI artifact (ghcr.io/cur8s/gitops)"]
    end

    subgraph Cluster["Consuming cluster"]
        F["Flux controllers"]
        S["OCIRepository and self-management Kustomization"]
        W["Other Cur8s packages and apps"]
    end

    I -. "1. Bootstrap or recovery" .-> F
    S -- "2. Declare source and ./deploy" --> F
    O -- "3. Continuous self-reconciliation" --> F
    F -- "4. Reconcile cluster workloads" --> W
```

The runtime lifecycle moves through three phases, independent of which CLI or automation runs them:

1. **Two-phase bootstrap:** Apply `install.yaml` directly to the Kubernetes API so the `flux-system`
   namespace, CRDs, RBAC, Services, and three controller Deployments come up. Only after Flux CRDs
   report `Established` and the controllers report `Available` does a second apply create the
   consumer's `OCIRepository` and self-management `Kustomization` (`path: ./deploy`, with pruning
   and health checks enabled).
2. **Steady-state self-management and upgrades:** Once those resources reconcile, `install.yaml` is
   out of the loop. Flux continuously reconciles its own installation from the declared OCI
   artifact. Upgrading the engine means advancing the version declared in the cluster's
   `OCIRepository`—never re-running `install.yaml`.
3. **Recovery:** If Flux becomes unavailable and cannot reconcile itself, reapplying the declared
   release's `install.yaml` with server-side apply restores the controllers so Flux can reclaim
   self-management. Because bootstrap and OCI payloads share identical bytes, recovery never
   introduces a divergent installation.

## Building on top of this engine

Once `gitops` is reconciling itself, the consuming cluster uses the same GitOps primitives to layer
the rest of the platform and its applications:

- **Consuming cluster repositories:** Declare additional `OCIRepository` (or Git) sources and
  `Kustomization` resources for each platform capability and application, controlling version
  selection (individually or from a Cur8s platform BOM) and rollout order (`dependsOn`). Per
  [Pre-rendered manifests](../product/01-pre-rendered-manifests.md#permitted-composition-and-environment-values),
  cluster-specific values enter only via static Kustomize overlays or Flux
  `postBuild.substituteFrom` backed by declared ConfigMaps and Secrets.
- **Downstream Cur8s packages:** Follow the same pre-rendered OCI model and Cur8s phase-directory
  convention (`crds/`, `deploy/`, `finalize/`). Splitting a package into phase directories lets a
  consuming cluster reconcile CRDs before workloads and final wiring with explicit `Kustomization`
  dependencies. Packages also carry `cur8s.io/*` OCI annotations and `cur8s.io/component: <name>`
  labels so every installed capability is uniformly inspectable through the Kubernetes API.
- **Opt-in notifications and webhooks:** Because `notification-controller` is installed, consumers
  can add `Provider`/`Alert` resources for reconciliation events or `Receiver` webhooks for
  immediate syncs without adding controllers—none are configured or exposed by default.

For operator commands covering bootstrap, inspection, upgrades, and recovery, see
[Install and operate](../how-to/01-install-and-operate.md). Continue to
[Package contract](01-package-contract.md) for what each release ships and how to inspect it in a
registry or cluster.
