# Package contract

Every release distributes the exact same pre-rendered controller installation through two channels,
tagged with this package's independent `vX.Y.Z` Semantic Version (see
[Independent versioning](../product/04-independent-versioning.md)):

- **OCI artifact (`oci://ghcr.io/cur8s/gitops:vX.Y.Z`):** Immutable payload used for steady-state
  reconciliation and in-place upgrades.
- **Bootstrap manifest (`install.yaml` on GitHub Release `vX.Y.Z`):** Static YAML used only for
  initial bootstrap or recovery when Flux is unavailable.

## Artifact layout

Consumers see a single file inside the OCI artifact:

```text
deploy/
└── flux.yaml
```

Placing the manifest under `deploy/` aligns this package with the Cur8s phase-directory convention
(`crds/`, `deploy/`, `finalize/`), so a consuming cluster's self-management `Kustomization` targets
`path: ./deploy`. Release metadata is attached as OCI manifest annotations rather than placed inside
the payload tree, keeping the packaged content strictly Kubernetes manifests.

## OCI metadata and cluster-side inspection

Every published OCI manifest carries Cur8s identity and standard OCI provenance annotations:

| Annotation | Meaning | Example |
| --- | --- | --- |
| `cur8s.io/component` | Capability package name | `gitops` |
| `cur8s.io/version` | Package release tag (`vMAJOR.MINOR.PATCH`) | `v0.1.0` |
| `cur8s.io/upstream-source` | Upstream project repository | `https://github.com/fluxcd/flux2` |
| `cur8s.io/upstream-version` | Bundled upstream Flux tag | `v2.10.1` |
| `cur8s.io/docs` | Package documentation URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.source` | Canonical package repository URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.revision` | Release tag and Git commit SHA | `v0.1.0@sha1:<commit>` |

At runtime, Flux surfaces these annotations on `OCIRepository.status.artifact.metadata` alongside
the reconciled digest and revision (`status.artifact.revision` and
`Kustomization.status.lastAppliedRevision`). On the installed Kubernetes resources themselves, every
object carries the stable label `cur8s.io/component: gitops`, while upstream `app.kubernetes.io/*`
labels remain intact. Consuming repositories may also add `cur8s.io/docs` and
`cur8s.io/upstream-source` annotations on their self-management `Kustomization`.

## Digest identity and immutability

Each release's OCI manifest carries a content-addressed `sha256`
[OCI descriptor digest](https://github.com/opencontainers/image-spec/blob/main/descriptor.md)
covering both the payload layer and its manifest annotations. Consumers can pin that digest on
`OCIRepository.spec.ref.digest` alongside the tag. Once published, a production tag (`vX.Y.Z`) never
changes its content.

> [!NOTE]
> OCI annotations describe origin and identity; they are not cryptographic signatures. Artifact
> signing and provenance attestations are not yet implemented.

---

If you are consuming or building on `gitops`, continue to
[Install and operate](../how-to/01-install-and-operate.md). If you maintain or contribute to this
repository, continue to [Repository and build pipeline](02-repository-and-build.md).
