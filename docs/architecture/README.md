# Architecture

> [!NOTE]
> Follow this reading path to understand the package boundary, rendering pipeline, artifact
> identity, and handoff to Flux self-management.

Read the overview first, then consult the explanation that owns the mechanism you are considering.

| Order | Document | What it explains |
| --- | --- | --- |
| 1 | [Overview](00-overview.md) | Package and consumer responsibilities, bootstrap, and the self-management boundary. |
| 2 | [From source to artifact](01-source-to-artifact.md) | Pinned inputs, explicit upstream capture, rendering, committed output, and verification boundaries. |
| 3 | [Artifact contents and metadata](02-artifact-contents-and-metadata.md) | Rendered installation payload, publication annotations, cluster-side identification, and reproducible OCI identity. |
| 4 | [Publication and self-management](03-publication-and-self-management.md) | Release contract, monotonic release pipeline, partial-failure recovery, self-management, and verification scope. |

The [product documents](../product/README.md) explain the purpose and choices this architecture
supports. Use the [install and operate guide](../how-to/01-install-and-operate.md) for installation,
upgrade, and recovery procedures, and the [documentation strategy](../README.md) when maintaining
these explanations.
