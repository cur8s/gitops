# Constrained Flux installation

> [!NOTE]
> Read this document to understand which Flux capabilities the package installs, how Cur8s
> recommends using them, and where the installed surface is broader than that recommendation.

The [vision](00-vision.md) calls for a predictable GitOps foundation. The package selects a small
Flux controller set for that purpose. Its operating model follows the
[pre-rendered-manifest philosophy](01-pre-rendered-manifests.md): construct deployment artifacts
before publication, declare the version and environment inputs, and reconcile the resulting
manifests.

## Installed controllers

| Controller | Role in the operating model |
| --- | --- |
| Source Controller | Acquire the declared deployment artifact and make it available for reconciliation. |
| Kustomize Controller | Compose and apply its manifests, then maintain convergence. |
| Notification Controller | Report reconciliation events to configured destinations, and optionally trigger immediate reconciliation of declared resources via incoming webhooks. |

These are the three controller Deployments in the rendered installation. Their upstream APIs
remain installed even when Cur8s recommends only a narrower use of them. A recommendation here
does not imply that the package disables every other capability of an installed controller.

## OCI for released configuration

Use `OCIRepository` as the canonical source for released deployment configuration. Git holds the
authored configuration and its review history; artifact construction produces the deployment
payload. Publishing that payload to an OCI registry separates its distribution from the tools and
source repository that produced it.

An OCI artifact has a content digest and can be consumed without rebuilding its source. The same
payload can be promoted across environments, with environment inputs declared separately.
Registries also provide an established distribution surface for replication, access control,
signing, and verification. Those ecosystem capabilities do not, by themselves, mean this package
has configured each of them.

The cluster definition selects the artifact version to reconcile. Upgrades follow changes to that
declaration; the recommended model does not use a policy that discovers and selects a newer
release during reconciliation.

`GitRepository` remains useful for directly authored manifest configuration during development or
when publishing an OCI artifact is impractical. That configuration must obey the same deterministic
composition rules. Prefer `OCIRepository` once configuration is packaged as a release artifact.

## Other installed source APIs

The installation includes the following additional Source Controller APIs. Their presence reflects
the upstream controller's surface, rather than an additional Cur8s deployment model.

| API | Upstream capability | Cur8s recommendation |
| --- | --- | --- |
| `Bucket` | Acquire artifacts from object storage. | Use OCI registries for released configuration. |
| `HelmRepository`, `HelmChart` | Locate, fetch, or package Helm chart archives. | Render charts during artifact construction and publish their manifests. The package does not install Helm Controller or the `HelmRelease` API. |
| `ExternalArtifact` | Let another controller expose an artifact for Flux consumption. | Publish deployment artifacts before they reach the cluster. In-cluster artifact generation is outside the recommended model. |

In particular, [`ExternalArtifact`](https://fluxcd.io/flux/components/source/externalartifacts/)
is an interoperability API; it does not generate or combine sources by itself. Upstream
[Source Watcher](https://fluxcd.io/flux/components/source/artifactgenerators/) uses artifact
generation to compose or split sources. Source Watcher is not installed by this package.

## Reconciliation of declared manifests

Kustomize Controller applies complete manifests or deterministic composition of the artifact's
files and declared values. Explicit environment substitution is permitted within the constraints
defined in [Pre-rendered manifests](01-pre-rendered-manifests.md#permitted-composition-and-environment-values).
The package's own controller installation is already fully rendered.

Artifact construction may use Helm, Kustomize, or other build-time tools. Their choice is the
author's responsibility; the published payload must follow this reconciliation model.

## Reporting and incoming webhooks

Notification Controller supports two complementary roles:

- **Outgoing reporting (`Alert` and `Provider`):** Report reconciliation events to configured
  external destinations, giving operators visibility into the GitOps engine.
- **Incoming webhooks (`Receiver`):** Accept authenticated external events through the internal
  `webhook-receiver` Service (and its `allow-webhooks` NetworkPolicy) to request immediate
  reconciliation of referenced Flux resources instead of waiting for the next polling interval.

Both capabilities remain installed as part of the unmodified upstream controller. The package does
not configure `Alert`, `Provider`, or `Receiver` resources and does not expose `webhook-receiver`
outside the cluster (`ClusterIP` only). Operators may opt into either capability by creating the
corresponding Flux resources and, for incoming webhooks, exposing `webhook-receiver` through their
own ingress or gateway configuration.

Using a [Receiver](https://fluxcd.io/flux/components/notification/receivers/) to trigger
reconciliation is compatible with Cur8s' operating model. A Receiver only accelerates convergence
toward state that is already declared; it does not discover newer image tags, select artifact
versions, or rewrite configuration. Those responsibilities stay outside the cluster, which is why
Image Reflector Controller and Image Automation Controller remain excluded below.

## Excluded controllers

| Controller | Reason for exclusion |
| --- | --- |
| Helm Controller | Renders and manages chart releases inside the cluster; Cur8s publishes the rendered manifests beforehand. |
| Image Reflector Controller and Image Automation Controller | Discover image versions and automate image-reference changes; Cur8s selects image versions during construction and release. |
| Source Watcher | Constructs deployment artifacts inside the cluster; Cur8s constructs them before publication. |

These exclusions bound the package's operating model. The
[install and operate guide](../how-to/01-install-and-operate.md) explains how to install, operate,
upgrade, and recover this selected installation.
