# Architecture

Read these documents in order to follow the full lifecycle of a release—from fetching upstream Flux
manifests and transforming them, through verification and publication, to bootstrapping and
self-managing a cluster.

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Pipeline overview](00-pipeline-overview.md) | The four-stage pipeline (fetch, transform, verify, release), how repository directories map to each stage, and `mise`'s role. |
| 2 | [Fetch and render](01-fetch-and-render.md) | Pinned `flux` CLI and `kustomize`, explicit upstream capture, offline rendering, and disposable committed output. |
| 3 | [Verification](02-verification.md) | Live k3d bootstrap, self-management, upgrade, and recovery tests, plus Kubernetes compatibility boundaries. |
| 4 | [Release artifacts](03-release-artifacts.md) | Dual-channel payload layout, Flux YAML label, OCI annotations, cluster inspection, and digest pinning. |
| 5 | [Publishing releases](04-publishing-releases.md) | Deterministic OCI packaging, four-stage monotonic publication, and partial-failure recovery. |
| 6 | [Bootstrap and self-management](05-bootstrap-and-self-management.md) | Two-step bootstrap, self-management handoff, upgrades, and recovery inside a consuming cluster. |

The [product documents](../product/README.md) explain the purpose and choices behind this design.
Use [Install and operate](../how-to/01-install-and-operate.md) for cluster operations and
[Local development](../how-to/00-local-development.md) for local build, verification, and release
commands.
