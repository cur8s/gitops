# Constrained Flux installation

Flux is modular by design: instead of installing its full suite, this package ships only the three
controllers needed to fetch, reconcile, and report on
[pre-rendered manifests](01-pre-rendered-manifests.md):

- **Source Controller:** Fetches the declared deployment artifact and makes it available inside the
  cluster.
- **Kustomize Controller:** Applies the artifact's manifests—within the composition boundaries in
  [Pre-rendered manifests](01-pre-rendered-manifests.md#permitted-composition-and-environment-values)—and
  keeps the cluster converged.
- **Notification Controller:** Reports reconciliation events externally (`Alert`, `Provider`) and
  optionally accepts opt-in webhooks
  ([`Receiver`](https://fluxcd.io/flux/components/notification/receivers/)) to trigger immediate
  reconciliation of already-declared state—none are configured or exposed outside the cluster by
  default.

Each controller ships unmodified from upstream Flux, so its full upstream API surface stays present
even where Cur8s recommends a narrower subset. In particular, Source Controller still installs CRDs
such as `Bucket`, `HelmRepository`, `HelmChart`, and
[`ExternalArtifact`](https://fluxcd.io/flux/components/source/externalartifacts/); their presence
reflects unmodified upstream packaging rather than supported Cur8s deployment models, and neither
Helm Controller (`HelmRelease`) nor
[Source Watcher](https://fluxcd.io/flux/components/source/artifactgenerators/) is installed.

Three Flux controller groups are deliberately left out because they move build or release decisions
into the cluster:

- **Helm Controller:** Renders and manages chart releases inside the cluster; Cur8s renders charts
  at build time instead.
- **Image Reflector and Image Automation Controllers:** Discover newer image tags and update
  versions automatically; Cur8s keeps version selection external.
- **Source Watcher:** Composes or generates deployment artifacts inside the cluster; Cur8s builds
  and publishes artifacts before deployment.

For why Flux itself was chosen with no bundled UI, continue to
[Kubernetes API only](03-kubernetes-api-only.md); for bootstrap, upgrade, and recovery steps, see
[Install and operate](../how-to/00-install-and-operate.md).
