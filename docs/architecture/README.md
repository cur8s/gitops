# Architecture

These documents cover two distinct halves: **package and cluster architecture** for operators and
builders using `gitops`, and **repository and delivery architecture** for maintainers working inside
this repository.

## Package and cluster architecture

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Bootstrap and self-management](00-bootstrap-and-self-management.md) | Two-step bootstrap, self-management handoff, upgrades, and recovery. |
| 2 | [Release artifacts](01-release-artifacts.md) | Dual-channel payload layout, Flux YAML label, OCI annotations, cluster inspection, and digest pinning. |

## Repository and delivery architecture

| Order | Document | What it explains |
| --- | --- | --- |
| 3 | [Building the manifests](02-building-the-manifests.md) | Pinned `flux` CLI and `kustomize`, explicit upstream capture, offline rendering, and disposable committed output. |
| 4 | [Verification](03-verification.md) | Render drift checks, live k3d bootstrap/upgrade/recovery tests, and Kubernetes compatibility boundaries. |
| 5 | [Release pipeline](04-release-pipeline.md) | Deterministic OCI packaging, four-stage monotonic publication, and partial-failure recovery. |

The [product documents](../product/README.md) explain the purpose and choices behind this design.
Use [Install and operate](../how-to/01-install-and-operate.md) for cluster operations and
[Local development](../how-to/00-local-development.md) for local build, verification, and release
commands.
