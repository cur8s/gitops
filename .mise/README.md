# Task tooling

[mise](https://mise.jdx.dev/getting-started.html) runs the executable tasks under `tasks/` with the
pinned toolchain in [`mise.toml`](../mise.toml). Use `mise tasks` for command discovery; keep
supporting helpers and configuration outside `tasks/` so they are never discovered as tasks:

- `cluster/`: [`cluster.sh`](cluster/cluster.sh) and [`k3d-config.yaml`](cluster/k3d-config.yaml)
  manage the repository's `dev` and `verify` k3d clusters;
  [`install-component.sh`](cluster/install-component.sh) installs Flux and verifies reconciled OCI
  digests using `FLUX_BOOTSTRAP_MANIFEST` and `FLUX_SYNC_PATH`;
  [`verify-upgrade.sh`](cluster/verify-upgrade.sh) verifies in-place OCI self-upgrades and
  Server-Side Apply bootstrap recovery on `verify`.
- `oci/`: [`oci.sh`](oci/oci.sh) pushes `artifacts/rendered/` reproducibly with `cur8s.io/*`
  annotations to local or remote registries, checks push authentication, and inspects/verifies
  published OCI manifests via `oras`.
- `release/`: [`git.sh`](release/git.sh) and [`github.sh`](release/github.sh) implement Git
  release-tag and GitHub Release preflight, publication, and verification helpers invoked by the
  `release:*` tasks.

[From source to artifact](../docs/architecture/01-source-to-artifact.md) explains the pipeline;
[Publication and self-management](../docs/architecture/03-publication-and-self-management.md)
explains the local verification and release boundaries.
