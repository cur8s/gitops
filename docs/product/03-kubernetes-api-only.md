# Kubernetes API only

> [!NOTE]
> Read this document to understand why this GitOps engine ships with no built-in UI, how operators
> inspect it with layered tools, and why Flux was chosen over alternatives like Argo CD and Carvel.

This package installs a headless GitOps engine. It does not bundle, require, or maintain a web UI
or a separate workflow server. All configuration and status live in standard Kubernetes resources
and are accessed through the Kubernetes API.

## One interface for humans and automation

The Kubernetes API already provides a single, authoritative view of both desired and observed
state. Keeping GitOps strictly on that API avoids running and securing a second control plane, and
it means humans, shell scripts, CI pipelines, and AI agents all work against the same interface.

Investing in `kubectl` and the Kubernetes resource model also compounds over time: the same
commands and mental model apply across clusters, providers, and years of upgrades rather than tying
day-to-day operations to one tool's dashboard.

## Layered tools instead of a bundled UI

Leaving a UI out of the GitOps engine does not limit operators to raw YAML. Any client that speaks
the Kubernetes API can be layered on top without changing what runs in the cluster:

- **`kubectl` and `flux`:** The baseline CLI interface for inspecting resources, checking
  reconciliation status, and triggering reconciliation when needed.
- **[k9s](https://k9scli.io):** A terminal UI for fast, live inspection of cluster resources over
  the Kubernetes API.
- **[Headlamp](https://headlamp.dev):** A browser and desktop UI that connects directly to the
  Kubernetes API and supports plugins—including Flux views—without embedding a UI in the GitOps
  engine itself.

These tools are optional choices owned by the operator, not dependencies of the package.

## Why Flux over alternatives

Two widely used alternatives were evaluated against these goals:

| Alternative | Trade-off |
| --- | --- |
| [Argo CD](https://argo-cd.readthedocs.io/en/stable/) | Offers a rich, UI-centered experience, which adds a separate web interface, workflow layer, and operational surface that this package intentionally avoids. |
| [Carvel](https://carvel.dev) | Aligns closely with build-time rendering and deterministic artifacts, but Flux has broader industry adoption, a larger multi-vendor contributor base, and stronger long-term ecosystem momentum. |

Flux fits the design directly: it is headless by design, modular enough to install only the
controllers needed (see [Constrained Flux installation](02-constrained-flux-installation.md)), and
driven solely through declarative Kubernetes resources.
