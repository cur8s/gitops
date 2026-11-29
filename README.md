# gitops — the Cur8s GitOps package

This repository builds the Cur8s `gitops` capability package (`ghcr.io/cur8s/gitops`),
rendering a constrained [Flux](https://fluxcd.io) installation once and publishing it as an
immutable, independently versioned OCI artifact. The installation includes only the source,
kustomize, and notification controllers, so clusters reconcile static manifests instead of
templates resolved at runtime.

## Prerequisites

| Concept | Why it matters here |
| --- | --- |
| [GitOps](https://opengitops.dev/) | Desired state is declared outside the cluster, versioned, and continuously reconciled into it; this package installs [Flux](https://fluxcd.io/flux/concepts/), the engine that does the reconciling. |
| [OCI artifacts](https://oras.land/docs/concepts/artifact) | Non-image content, such as Kubernetes manifests, stored and distributed through OCI registries; this package ships as one. |

| Software | What it gives us |
| --- | --- |
| [mise](https://mise.jdx.dev/installing-mise.html) | The same toolchain and commands on every machine: exact, checksum-verified tool versions from [`mise.toml`](mise.toml), and every command as a task. |
| [Docker](https://docs.docker.com/get-started/get-docker/) | The full end-to-end test on your own machine: k3d runs disposable Kubernetes clusters and registries in Docker, with no shared cluster or cloud account. |

## Read next

1. [Vision](docs/product/00-vision.md): what this package is, why it exists, and what distinguishes its approach.
2. [Pre-rendered manifests](docs/product/01-pre-rendered-manifests.md): which decisions resolve before deployment and what reconciliation may compose.
3. [Constrained Flux installation](docs/product/02-constrained-flux-installation.md): installed controllers, source recommendations, and capability boundaries.
4. [Kubernetes API only](docs/product/03-kubernetes-api-only.md): why there is no built-in UI, optional inspection tools, and why Flux over Argo CD or Carvel.
5. [Install and operate](docs/how-to/01-install-and-operate.md): bootstrap, steady-state inspection, upgrades, and recovery.
6. [Architecture overview](docs/architecture/00-overview.md): package ownership, bootstrap, and self-management.
7. [From source to artifact](docs/architecture/01-source-to-artifact.md): captured inputs, authored configuration, disposable output, and regeneration checks.
8. [Local development](docs/how-to/00-local-development.md): setup, rendering, disposable environments, and verification.
