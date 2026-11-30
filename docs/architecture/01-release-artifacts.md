# Release artifacts

Every release ships the exact same Flux YAML under one `v`-prefixed Semantic Version
([Independent versioning](../product/04-independent-versioning.md)): an immutable OCI artifact at
`oci://ghcr.io/cur8s/gitops:vX.Y.Z` for steady-state reconciliation, and a matching `install.yaml`
on GitHub Releases for bootstrap and recovery. Inside the OCI artifact, that file lives at
`deploy/flux.yaml` so a cluster's self-management `Kustomization` can target `./deploy`, following
the Cur8s phase-directory convention (`crds/`, `deploy/`, `finalize/`).

In the Flux YAML itself, Cur8s adds only one label—`cur8s.io/component: gitops`—to every installed
Kubernetes resource, leaving upstream Flux labels untouched. No Cur8s annotations or version
numbers are written into the YAML.

All version and provenance details live on the OCI artifact instead. Publishing attaches seven OCI
annotations to the artifact:

| Annotation | Meaning | Example |
| --- | --- | --- |
| `cur8s.io/component` | Capability package name | `gitops` |
| `cur8s.io/version` | Package release tag | `v0.1.0` |
| `cur8s.io/upstream-source` | Upstream project repository | `https://github.com/fluxcd/flux2` |
| `cur8s.io/upstream-version` | Bundled upstream Flux tag | `v2.10.1` |
| `cur8s.io/docs` | Package documentation URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.source` | Canonical package repository URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.revision` | Release tag and Git commit SHA | `v0.1.0@sha1:<commit>` |

Flux exposes these annotations inside the cluster on `OCIRepository.status.artifact.metadata`,
alongside the reconciled revision and `sha256`
[OCI descriptor digest](https://github.com/opencontainers/image-spec/blob/main/descriptor.md). That
digest covers both the payload layer and its annotations, so clusters can pin it on
`OCIRepository.spec.ref.digest` alongside the tag. OCI annotations describe origin and identity
rather than cryptographic signatures; artifact signing and provenance attestations are not yet
implemented.

If you are consuming or building on `gitops`, continue to
[Install and operate](../how-to/01-install-and-operate.md). If you maintain or contribute to this
repository, continue to [Repository and build pipeline](02-repository-and-build.md).
