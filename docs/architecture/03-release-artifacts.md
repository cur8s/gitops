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

All version and provenance details live on the OCI artifact instead. Publishing attaches seven
annotations to the artifact:

| Annotation | Meaning | Example |
| --- | --- | --- |
| `cur8s.io/component` | Capability package name | `gitops` |
| `cur8s.io/version` | Package release tag | `vX.Y.Z` |
| `cur8s.io/upstream-source` | Upstream project repository | `https://github.com/fluxcd/flux2` |
| `cur8s.io/upstream-version` | Bundled upstream Flux tag | `vA.B.C` |
| `cur8s.io/docs` | Package documentation URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.source` | Canonical package repository URL | `https://github.com/cur8s/gitops` |
| `org.opencontainers.image.revision` | Release tag and Git commit SHA | `vX.Y.Z@sha1:<commit>` |

Flux exposes the annotations on `OCIRepository.status.artifact.metadata`. The
`status.artifact.revision` field includes the registry's OCI manifest digest. A tag selection
reports `vX.Y.Z@sha256:…`. A digest selection reports `sha256:…`, even when a tag is also set.
`status.artifact.digest` identifies the archive stored by Flux.

The [OCI manifest digest](https://github.com/opencontainers/image-spec/blob/main/manifest.md) covers
the layer descriptors and manifest annotations. To pin the release, use the OCI manifest digest
from the GitHub Release notes in `OCIRepository.spec.ref.digest`. The annotations record origin
and identity. Artifact signing and provenance attestations are not yet implemented.

Continue to [Publishing releases](04-publishing-releases.md) for how these artifacts are packaged
and published, or jump to [Bootstrap](05-bootstrap.md) for how a cluster consumes them.
