# Vision

This project provides an opinionated [Flux](https://fluxcd.io) installation that gives a Kubernetes
cluster a dependable GitOps engine. Built for Cur8s—a curated Kubernetes platform for solo builders
and small teams—it works on any standard cluster, though it is not a general-purpose Flux
distribution.

The goal is a cluster that is easy to administer: straightforward to install, patch, troubleshoot,
secure, and reason about. Instead of turning upkeep into the job itself, the cluster reliably
provides the services applications need, such as databases, message queues, and security. This
GitOps engine is the foundation that makes that possible: you can inspect what will run before it
reaches a cluster, trust that the same inputs produce the same result across environments, roll out
patches only when you choose, and recover without detective work.

Five choices define this approach:

- **Render before deploying:** Build the final manifests before deployment so the published
  artifact and declared environment inputs determine exactly what runs, making every change
  auditable ahead of time ([Pre-rendered manifests](01-pre-rendered-manifests.md)).
- **Only the controllers you need:** Leave out capabilities that generate manifests or update
  versions inside the cluster, reducing the privileges and moving parts you have to secure and
  understand ([Constrained Flux installation](02-constrained-flux-installation.md)).
- **No extra UI, just Kubernetes:** Manage everything through standard Kubernetes resources, with
  no separate dashboard or workflow tool to learn or maintain, so humans, scripts, and AI agents
  all share the same interface ([Kubernetes API only](03-kubernetes-api-only.md)).
- **Versioned as a capability, not a Flux mirror:** Manage Flux and its opinionated configuration
  as one curated unit—which is why this package is named `gitops` rather than `flux` and carries
  its own Semantic Version, while still surfacing the bundled Flux version so you can always
  identify what is running ([Independent versioning](04-independent-versioning.md)).
- **Simple bootstrap and self-management:** Install onto a bare cluster with no pre-existing
  registry credentials, then let Flux reconcile itself from there
  ([Bootstrap and self-management](../architecture/05-bootstrap-and-self-management.md),
  [Install and operate](../how-to/01-install-and-operate.md)).

At the heart of this approach is a hard line between **decision time** outside the cluster and
**runtime** inside it: *render once, reconcile forever*.
