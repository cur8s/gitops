# Pre-rendered manifests

Every Cur8s package and application reconciled by this GitOps engine follows one rule: render the
final Kubernetes manifests before publication, never inside the cluster. Versioning a template in
Git does not preserve the YAML it will produce; publishing the rendered manifests does.

## Why in-cluster rendering breaks predictability

Tools like Helm let templates inspect a live cluster while rendering—checking installed APIs or
querying existing resources through
[cluster capability checks and resource lookups](https://docs.helm.sh/docs/chart_template_guide/function_list/#kubernetes-and-chart-functions).
Once output depends on live cluster state, a chart version and values file no longer determine what
actually gets deployed. Two clusters given the exact same inputs can end up with different
resources, and re-rendering the same chart after a Kubernetes upgrade or CRD change can silently
alter its output. When something breaks, troubleshooting or recovery means reconstructing not just
the declared configuration, but the cluster state that existed when the chart last rendered.

Moving rendering out of the cluster solves this without banning Helm or other templating tools.
Package authors can still use Helm, Kustomize, or any build-time generator they prefer—they simply
publish the rendered YAML instead of the unresolved chart.

## Render once, reconcile forever

Separating build time from reconciliation splits delivery into three clean stages:

| Stage | What happens | Recorded output |
| --- | --- | --- |
| Build and publish | Resolve templates, Helm charts, component versions, and resource structure. | An immutable, inspectable OCI artifact. |
| Cluster declaration | Select the artifact version and declare any per-cluster values. | Versioned configuration outside the cluster. |
| Reconciliation | Combine the artifact with declared values, apply the manifests, and correct drift. | Applied resources and live reconciliation status. |

Because every choice that shapes the manifests is already settled in the published artifact,
reconciliation stays strictly mechanical: Flux applies what was declared and never renders charts,
discovers newer versions, or branches on live cluster state.

## Permitted composition and environment values

Real clusters are never identical—development, staging, and production need different domains, DNS
zones, and secret references. If the published artifact is immutable, those per-cluster values
still need a safe way in.

Reconciliation allows two deterministic mechanisms: combining static files from the artifact with
Kustomize overlays (without remote dependencies or live cluster lookups), and substituting declared
values into fixed fields through Flux's
[`postBuild.substituteFrom`](https://fluxcd.io/flux/components/kustomize/kustomizations/#post-build-variable-substitution)
using explicitly referenced ConfigMaps and Secrets. A public domain name, cluster identifier, or
secret reference can fill a field in an existing resource; environment inputs must never introduce
new resource structure, toggle features, or pull undeclared dependencies.

Whenever a package uses substitution, those referenced ConfigMaps and Secrets become part of its
declared inputs—changing them changes the desired manifests even when the artifact version stays
the same. The `gitops` package's own controller installation needs no substitution at all: its
manifests are fully rendered before publication, and the consuming cluster supplies only the
artifact source, version, and self-management `Kustomization` (see
[Architecture overview](../architecture/00-overview.md)).

## Boundaries of this guarantee

Pre-rendering makes the desired manifests reproducible, auditable ahead of time, and easy to
compare across environments, but it does not guarantee identical runtime behavior everywhere.
Kubernetes still validates every resource against its API server, controllers still react to live
cluster conditions, and an incompatible Kubernetes version remains incompatible. End-to-end
verification against the target Kubernetes version is still required before publishing a release.
