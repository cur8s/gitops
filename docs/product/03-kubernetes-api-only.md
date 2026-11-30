# Kubernetes API only

This package installs a GitOps engine with no built-in web UI or separate workflow server. All
configuration and status live in standard Kubernetes resources, accessed exclusively through the
Kubernetes API.

## One interface for humans and automation

The Kubernetes API already provides a single, authoritative view of both desired and observed
state. Keeping GitOps strictly on that API avoids running, upgrading, and securing a second control
plane, and means humans, shell scripts, CI pipelines, and AI agents all work against the same
interface.

Investing in `kubectl` and the Kubernetes resource model also pays off over time: the same commands
and mental model carry across clusters, providers, and years of upgrades rather than tying
day-to-day operations to one tool's dashboard.

## Layered tools instead of a bundled UI

Leaving a UI out of the GitOps engine does not limit operators to raw YAML. Any client that speaks
the Kubernetes API can be layered on top without changing what runs in the cluster. Most daily work
needs only `kubectl` and the `flux` CLI to inspect resources, check reconciliation status, or
trigger an immediate reconcile. Operators who want richer interactive views can add API-faithful
tools on their own terms—such as [k9s](https://k9scli.io) in the terminal or
[Headlamp](https://headlamp.dev) in the browser or desktop, which supports Flux plugins while
talking directly to the Kubernetes API. Because these clients sit outside the cluster engine, they
are optional choices rather than package dependencies.

## Why Flux over alternatives

Two widely used alternatives were evaluated against these goals:

| Alternative | Trade-off |
| --- | --- |
| [Argo CD](https://argo-cd.readthedocs.io/en/stable/) | Offers a rich, UI-centered experience, which adds a separate web interface, workflow layer, and operational surface that this package intentionally avoids. |
| [Carvel](https://carvel.dev) | Aligns closely with build-time rendering and deterministic artifacts, but Flux has broader industry adoption, a larger multi-vendor contributor base, and stronger long-term ecosystem momentum. |

Flux fits the design directly: it works purely through declarative Kubernetes resources, ships with
no mandatory UI, and is modular enough to install only the controllers needed (see
[Constrained Flux installation](02-constrained-flux-installation.md)).

To see how this package is built, packaged, and reconciled, continue to the
[Architecture overview](../architecture/00-overview.md), or jump straight to
[Install and operate](../how-to/01-install-and-operate.md).
