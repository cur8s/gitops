# Kubernetes API only

This package installs a GitOps engine with no built-in web UI or separate workflow server. All
configuration and status live in standard Kubernetes resources, accessed exclusively through the
Kubernetes API. Keeping GitOps on that single API avoids running, upgrading, and securing a second
control plane, and gives humans, shell scripts, CI pipelines, and AI agents the same durable
interface across clusters and years of upgrades.

Leaving a UI out of the engine does not limit operators to raw YAML. Most daily work needs only
`kubectl` and the `flux` CLI to inspect resources, check status, or trigger a reconcile. When a
visual view is helpful, operators can bring their own client-side tools—such as
[k9s](https://k9scli.io) in the terminal, or the CNCF [Headlamp](https://headlamp.dev) project as a
client-side desktop or browser UI with Flux plugins. Using a client-side UI like Headlamp still
fits this product's definition completely: it runs on the operator's machine and talks directly to
the standard Kubernetes API, without adding a web server, custom workflow layer, or second control
plane inside the cluster.

Those goals are also why this package uses Flux rather than two widely used alternatives:

- **[Argo CD](https://argo-cd.readthedocs.io/en/stable/):** Built around a rich, cluster-hosted web
  UI and workflow layer—introducing exactly the extra operational surface this package avoids.
- **[Carvel](https://carvel.dev):** Shares the focus on build-time rendering and deterministic
  artifacts, but Flux has broader industry adoption, a larger multi-vendor contributor base, and
  stronger long-term ecosystem momentum.

Flux operates strictly through declarative Kubernetes resources, requires no bundled UI, and is
modular enough to ship only the controllers needed
([Constrained Flux installation](02-constrained-flux-installation.md)). To see how this package is
built, packaged, and reconciled, continue to the
[Architecture overview](../architecture/00-overview.md), or jump straight to
[Install and operate](../how-to/01-install-and-operate.md).
