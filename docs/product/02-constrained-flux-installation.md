# Constrained Flux installation

Flux is modular by design: instead of installing its full suite, this package ships only the three
controllers needed to fetch, reconcile, and report on
[pre-rendered manifests](01-pre-rendered-manifests.md). Any controller that templates charts,
discovers newer image tags, or generates artifacts inside the cluster is left out.

## What is installed—and what is excluded

| Controller | Status | Role or reason for exclusion |
| --- | --- | --- |
| Source Controller | Installed | Fetches the declared deployment artifact and makes it available in the cluster. |
| Kustomize Controller | Installed | Applies the artifact's manifests (plus any permitted composition) and maintains convergence. |
| Notification Controller | Installed | Reports reconciliation events externally and optionally triggers immediate reconciliation via incoming webhooks. |
| Helm Controller | Excluded | Renders and manages chart releases inside the cluster; Cur8s renders charts at build time instead. |
| Image Reflector & Image Automation Controllers | Excluded | Discover image tags and automate version updates in-cluster; Cur8s keeps version selection external. |
| Source Watcher | Excluded | Composes or generates deployment artifacts inside the cluster; Cur8s constructs artifacts before publication. |

The three installed controllers are the only controller Deployments in the rendered package. Because
each ships unmodified from upstream Flux, its full upstream API surface stays present even where
Cur8s recommends a narrower subset—a recommendation here does not mean the package patches out
unused CRDs.

## Sources: OCI for releases, Git when needed

`OCIRepository` is the canonical source for released packages. Git holds authored configuration and
review history, while publishing the rendered manifests to an OCI registry separates distribution
from the source repository and build tools. An OCI artifact carries a content digest, can be
promoted across environments without rebuilding, and benefits from standard registry replication,
access control, and verification (though this package does not configure signing or replication for
you). Upgrades happen only when a cluster definition changes the declared artifact version—never
through an in-cluster discovery policy.

`GitRepository` remains useful during development or whenever directly authored manifests are
impractical to package as OCI, as long as they follow the same deterministic rules. Once
configuration is packaged as a release, prefer `OCIRepository`.

Because Source Controller is unmodified upstream Flux, it also installs CRDs for `Bucket`,
`HelmRepository`, `HelmChart`, and
[`ExternalArtifact`](https://fluxcd.io/flux/components/source/externalartifacts/). Their presence
reflects upstream packaging rather than supported Cur8s deployment models: use OCI instead of
object-storage `Bucket` sources, render Helm charts at build time (there is no Helm Controller or
`HelmRelease` API), and publish artifacts before deployment (`ExternalArtifact` is only an
interoperability API—upstream
[Source Watcher](https://fluxcd.io/flux/components/source/artifactgenerators/), which generates
artifacts in-cluster, is not installed).

## Reconciliation with Kustomize Controller

Kustomize Controller applies the rendered manifests and corrects drift continuously. It accepts
static Kustomize overlays and explicit environment substitution only within the boundaries defined
in [Pre-rendered manifests](01-pre-rendered-manifests.md#permitted-composition-and-environment-values);
this package's own controller installation is already fully rendered and requires no substitution.

## Reporting and incoming webhooks

Notification Controller ships unmodified and supports two complementary capabilities: outgoing
event reporting through `Alert` and `Provider` resources, and incoming webhooks through
[`Receiver`](https://fluxcd.io/flux/components/notification/receivers/) resources backed by the
internal `webhook-receiver` `ClusterIP` Service (and its `allow-webhooks` NetworkPolicy).

The package does not create any `Alert`, `Provider`, or `Receiver` resources by default, nor does
it expose `webhook-receiver` outside the cluster. Operators can opt into reporting by creating
`Alert` and `Provider` resources, or opt into webhook-triggered reconciliation by creating a
`Receiver` and exposing `webhook-receiver` through their own ingress or gateway.

Using a `Receiver` fits Cur8s' operating model because an incoming webhook only triggers immediate
reconciliation of state that is already declared instead of waiting for the next polling interval.
It never discovers new image tags, selects artifact versions, or rewrites configuration—those
decisions stay outside the cluster, which is why the Image Reflector and Image Automation
controllers remain excluded.

For why Flux itself was chosen with no bundled UI, continue to
[Kubernetes API only](03-kubernetes-api-only.md); for bootstrap, upgrade, and recovery steps, see
[Install and operate](../how-to/01-install-and-operate.md).
