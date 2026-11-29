# Product

> [!NOTE]
> Follow this reading path to understand the package's purpose, reconciliation model, and
> selected Flux capabilities.

Read the documents in order when getting acquainted with the package, or return to the one that
owns the question you are considering.

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Vision](00-vision.md) | What this package is, why it exists, and what distinguishes its approach. |
| 2 | [Pre-rendered manifests](01-pre-rendered-manifests.md) | Decisions before deployment, deterministic reconciliation, and explicitly declared environment values. |
| 3 | [Constrained Flux installation](02-constrained-flux-installation.md) | Controller selection, recommended source usage, Notification Controller contract, and exclusions. |
| 4 | [Kubernetes API only](03-kubernetes-api-only.md) | Headless operation, optional layered inspection tools, and why Flux was chosen over Argo CD and Carvel. |

Continue with the [architecture overview](../architecture/00-overview.md) to understand the package mechanisms, or use the
[install and operate guide](../how-to/01-install-and-operate.md) to install, operate, upgrade, and recover it. The
[documentation strategy](../README.md) explains how this collection is organized and maintained.
