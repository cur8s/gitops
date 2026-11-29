# Artifact contents and metadata

> [!NOTE]
> Read this document to understand the rendered installation payload, OCI publication metadata,
> reproducible OCI digests, and how release identity is inspected in a registry or cluster.

[From source to artifact](01-source-to-artifact.md) explains how rendering produces the committed
tree. This document describes that tree and the metadata added when it is published.

## Rendered payload layout

The rendered tree contains the single installation payload under the Cur8s `deploy/` phase
directory. Publication packages paths relative to `rendered/`, so the local prefix is
absent inside the OCI artifact:

```text
rendered/
└── deploy/
    └── flux.yaml
```

| File | Purpose | How it is used |
| --- | --- | --- |
| [`deploy/flux.yaml`](../../rendered/deploy/flux.yaml) | Complete controller installation: namespace, CRDs, permissions, Services, and Deployments. | Applied directly for bootstrap (`install.yaml` on the GitHub Release) and reconciled from the artifact's `deploy/` directory. |

Consuming clusters supply both the `OCIRepository` and the self-management `Kustomization`
selecting `path: ./deploy`. Keeping `deploy/` aligns this package with the Cur8s phase-directory
convention (`crds/`, `deploy/`, `finalize/`) shared across capability packages. The
[overview](00-overview.md#self-management-boundary) defines that ownership boundary;
[Install and operate](../how-to/01-install-and-operate.md) shows the production manifests.

Release metadata is carried as OCI manifest annotations rather than an inert file inside
`rendered/`, because Flux already records directly applied ownership labels on resources
and surfaces OCI revision, digest, and annotations on `OCIRepository.status.artifact`.

## Publication annotations

[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) (used by
[`release:publish:oci`](../../.mise/tasks/release/publish/oci),
[`release:publish:gh`](../../.mise/tasks/release/publish/gh),
[`dev:update`](../../.mise/tasks/dev/update), and
[`scripts/cluster/install-component.sh`](../../scripts/cluster/install-component.sh)) packages and
pushes `rendered/` with `flux push artifact --reproducible --output=json` and inspects
remote manifests with `oras`. It attaches these custom OCI manifest annotations from
[`mise.toml`](../../mise.toml):

| Annotation | Value source | Example |
| --- | --- | --- |
| `cur8s.io/component` | `COMPONENT_NAME` | `gitops` |
| `cur8s.io/version` | `COMPONENT_TAG` (`v{{ env.COMPONENT_VERSION }}`) | `v0.1.0` |
| `cur8s.io/upstream-source` | `UPSTREAM_SOURCE` | `https://github.com/fluxcd/flux2` |
| `cur8s.io/upstream-version` | `UPSTREAM_TAG` (`v{{ env.UPSTREAM_VERSION }}`) | `v2.10.1` |
| `cur8s.io/docs` | `COMPONENT_DOCS` | `https://github.com/cur8s/gitops` |

The script also sets canonical provenance inputs so OCI manifests do not vary across machines or
checkout modes:

- `--source="$COMPONENT_SOURCE"` sets `org.opencontainers.image.source` to the canonical repository
  URL from `mise.toml`, rather than a machine-local Git remote URL (SSH vs. HTTPS).
- `--revision` sets `org.opencontainers.image.revision` in `<ref>@sha1:<commit>` format. When
  `HEAD` matches `COMPONENT_TAG`, the script selects `COMPONENT_TAG` before checking the current
  branch name, so laptop runs on `main` and GitHub Actions detached-tag checkouts produce the exact
  same revision string (`vX.Y.Z@sha1:<sha>`). For untagged local development commits, it falls back
  to the branch name, an exact tag, or `HEAD`.

See the [Flux OCI metadata documentation](https://fluxcd.io/flux/cheatsheets/oci-artifacts/) for
how Flux stores and exposes these annotations.

The destination tag is passed explicitly to `scripts/oci/oci.sh push`. Local `dev` and
`verify` pushes use fixed tags (`dev` and `verify`) in disposable k3d registries, while
`release:publish:oci` always publishes to `CUR8S_REGISTRY` at `COMPONENT_TAG` (`vX.Y.Z`) from a
clean, tagged checkout verified against `origin`.

## Cluster-side identification

The deploy overlay adds `cur8s.io/component: gitops` to installation resources. Consuming
repositories may also place `cur8s.io/docs` and `cur8s.io/upstream-source` annotations on their
self-management `Kustomization` (as shown in
[Install and operate](../how-to/01-install-and-operate.md) and used by this
repository's local [`test/sync.yaml`](../../test/sync.yaml)). These are stable component markers,
rather than version-bearing records.

At runtime, operators and tooling inspect the reconciled package version, upstream version, Git
revision, and OCI manifest digest directly on `OCIRepository/gitops` (`status.artifact.revision`
and `status.artifact.metadata`), alongside `Kustomization/gitops` (`status.lastAppliedRevision`).
Upstream `app.kubernetes.io/*` labels remain on the generated installation and are not used as a
substitute for Cur8s OCI annotations.

## File identity and reproducible OCI identity

An [OCI descriptor digest](https://github.com/opencontainers/image-spec/blob/main/descriptor.md)
identifies the exact bytes of the OCI manifest, covering both the compressed payload layer and its
manifest metadata.

[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh) passes
[`--reproducible`](https://fluxcd.io/flux/cmd/flux_push_artifact/) (normalizing
`org.opencontainers.image.created` to `1970-01-01T00:00:00Z` and tar timestamps) together with
canonical `--source` and `--revision` values. Because all inputs are deterministic for a tagged
commit, `verify:run` pushing to the disposable k3d registry and `release:publish:oci` pushing to
`ghcr.io/cur8s/gitops:vX.Y.Z` produce the exact same `sha256:...` OCI manifest digest, verified
before and after publication via `oras`.

Metadata annotations describe origin and identity; they are not cryptographic signatures or
verified provenance. Cryptographic signing is not yet implemented in the release scripts.
