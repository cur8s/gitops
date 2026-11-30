# Product

Read the documents in order when getting acquainted with the package, or jump directly to the one
that owns the question you are considering.

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Vision](00-vision.md) | What this package is, why it exists, and what distinguishes its approach. |
| 2 | [Pre-rendered manifests](01-pre-rendered-manifests.md) | Why manifests are rendered before deployment, OCI artifact distribution, and permitted environment values. |
| 3 | [Constrained Flux installation](02-constrained-flux-installation.md) | Which Flux controllers are installed, which are excluded, and why. |
| 4 | [Kubernetes API only](03-kubernetes-api-only.md) | Why there is no built-in UI, optional client-side tools like Headlamp and k9s, and why Flux over Argo CD and Carvel. |
| 5 | [Independent versioning](04-independent-versioning.md) | Why this package is named `gitops` with its own Semantic Version, rejected versioning schemes, provenance visibility, and roll-forward immutability. |

Continue with [Bootstrap and self-management](../architecture/00-bootstrap-and-self-management.md)
to understand how `gitops` bootstraps and reconciles itself, or use the
[install and operate guide](../how-to/01-install-and-operate.md) to install, operate, upgrade, and
recover it. The [documentation strategy](../README.md) explains how this collection is organized
and maintained.
