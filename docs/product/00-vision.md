# Vision

This project provides an opinionated [Flux](https://fluxcd.io) installation that gives a Kubernetes
cluster a predictable, self-managing GitOps engine. It is built as the GitOps foundation for Cur8s,
a curated Kubernetes platform, and works on any supported Kubernetes cluster.

The goal is a Kubernetes cluster that is easy to administer — straightforward to install, patch,
troubleshoot, secure, and reason about — so it can reliably offer the services needed to build
applications, such as databases, message queues, and security infrastructure, instead of turning
cluster upkeep into the job itself. A predictable GitOps engine is the foundation that makes that
possible: you can see what will run before it touches a cluster, trust that the same configuration
produces the same result across environments, apply patches only when you choose, and recover
without detective work.

To deliver those outcomes, this project draws a hard line between **decision time** (outside the
cluster) and **runtime** (inside the cluster): *render once, reconcile forever*. The cluster does
not interpret configuration or invent changes on its own; it simply converges toward state that was
already decided and reviewed.

Four choices define this approach:

- **Pre-rendered intent:** Everything the cluster needs is resolved before deployment, so what you
  review is what runs — identically across environments; see
  [Pre-rendered manifests](01-pre-rendered-manifests.md).
- **Minimal by exclusion:** Capabilities that make runtime decisions inside the cluster are
  deliberately left out, keeping the engine small, understandable, and predictable; see
  [Constrained Flux installation](02-constrained-flux-installation.md).
- **Headless, API-only control:** There is no separate UI or workflow layer to learn or maintain;
  humans, scripts, and AI agents all work through the same declarative Kubernetes API.
- **Clean bootstrap and self-management:** The engine starts cleanly on a bare Kubernetes cluster
  with no pre-existing credentials, then manages its own installation from there; see
  [Architecture overview](../architecture/00-overview.md) and
  [Install and operate](../how-to/01-install-and-operate.md).
