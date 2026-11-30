# Architecture

These documents cover two distinct halves: **package and cluster architecture** for operators and
builders using `gitops`, and **repository and delivery architecture** for maintainers working inside
this repository.

## Package and cluster architecture

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Bootstrap and self-management](00-bootstrap-and-self-management.md) | Two-step bootstrap, self-management handoff, upgrades, and recovery. |
| 2 | [Release artifacts](01-release-artifacts.md) | Dual-channel payload layout, `cur8s.io/*` OCI annotations, cluster-side inspection, and digest pinning. |

## Repository and delivery architecture

| Order | Document | What it explains |
| --- | --- | --- |
| 3 | [Repository and build pipeline](02-repository-and-build.md) | Repository layout, pinned inputs, explicit upstream capture, deterministic rendering, and verification boundaries. |
| 4 | [Release pipeline](03-release-pipeline.md) | Reproducible OCI packaging, monotonic release invariants, four-stage publication, and partial-failure recovery. |

The [product documents](../product/README.md) explain the purpose and choices behind this design.
Use [Install and operate](../how-to/01-install-and-operate.md) for cluster operations and
[Local development](../how-to/00-local-development.md) for local build, verification, and release
commands.
