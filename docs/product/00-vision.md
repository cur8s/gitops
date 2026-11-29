# Vision

This project provides an opinionated [Flux](https://fluxcd.io) installation that gives a Kubernetes
cluster a dependable GitOps engine. Built as the GitOps foundation for Cur8s — a curated Kubernetes
platform for solo builders and small teams — it works on any standard Kubernetes cluster, though it
is not a general-purpose Flux distribution.

The goal is a Kubernetes cluster that is easy to administer — straightforward to install, patch,
troubleshoot, secure, and reason about — so it can reliably offer the services needed to build
applications, such as databases, message queues, and security infrastructure, instead of turning
cluster upkeep into the job itself. This GitOps engine is the foundation that makes that possible:
you can inspect what will run before it applies, trust that the same inputs produce the same
outcome across environments, apply patches only when you choose, and recover without detective
work.

Four choices define this approach:

- **Render before deploying:** Build the final manifests before deployment so the published
  artifact and declared environment inputs determine exactly what runs — auditable before anything
  touches a cluster ([Pre-rendered manifests](01-pre-rendered-manifests.md)).
- **Only the controllers you need:** Leave out any capability that generates manifests or updates
  versions on its own inside the cluster, reducing the controllers, privileges, and moving parts
  you have to secure and understand
  ([Constrained Flux installation](02-constrained-flux-installation.md)).
- **No extra UI, just Kubernetes:** Manage everything through standard Kubernetes resources with no
  separate UI or workflow tool to learn or maintain, so humans, scripts, and AI agents all use the
  same interface.
- **Simple bootstrap and self-management:** Install onto a bare Kubernetes cluster with no
  pre-existing registry credentials, then let Flux reconcile its own installation
  ([Architecture overview](../architecture/00-overview.md),
  [Install and operate](../how-to/01-install-and-operate.md)).

Together, these choices draw a hard line between **decision time** outside the cluster and
**runtime** inside it: *render once, reconcile forever*.
