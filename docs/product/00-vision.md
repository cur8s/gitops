# Vision

This project provides an opinionated [Flux](https://fluxcd.io) installation that gives a Kubernetes
cluster a dependable GitOps engine. Built as the GitOps foundation for Cur8s — a curated Kubernetes
platform for solo builders and small teams — it works on any standard Kubernetes cluster that
shares this operating model; it is not a general-purpose Flux distribution.

The goal is a Kubernetes cluster that is easy to administer — straightforward to install, patch,
troubleshoot, secure, and reason about — so it can reliably offer the services needed to build
applications, such as databases, message queues, and security infrastructure, instead of turning
cluster upkeep into the job itself. A disciplined GitOps engine is the foundation that makes that
possible: you can inspect what will run before it applies, trust that the same inputs produce the
same outcome across environments, apply patches only when you choose, and recover without detective
work.

To deliver those outcomes, this project draws a hard line between **decision time** (outside the
cluster) and **runtime** (inside the cluster): *render once, reconcile forever*. Four choices
define this approach:

- **Pre-rendered intent:** Templates and structural choices are resolved before deployment, so the
  resulting manifests are fully determined by the published artifact and your declared environment
  inputs — auditable before anything touches a cluster; see
  [Pre-rendered manifests](01-pre-rendered-manifests.md).
- **Minimal by exclusion:** Capabilities that make runtime decisions inside the cluster are
  deliberately left out, leaving fewer controllers, privileges, and moving parts to secure and
  understand; see [Constrained Flux installation](02-constrained-flux-installation.md).
- **Headless, API-only control:** There is no separate UI or workflow layer to learn or maintain;
  humans, scripts, and AI agents all work through the same declarative Kubernetes API.
- **Clean bootstrap and self-management:** The engine installs cleanly onto a bare Kubernetes
  cluster without pre-existing registry credentials, then takes over reconciling its own
  installation; see [Architecture overview](../architecture/00-overview.md) and
  [Install and operate](../how-to/01-install-and-operate.md).
