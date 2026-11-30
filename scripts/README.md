# Helper scripts

Standalone Bash helpers and cluster config invoked by [mise tasks](../.mise/README.md) with the
pinned toolchain and environment from [`mise.toml`](../mise.toml). Execute these through `mise`
rather than sourcing them; each script guards its required environment variables.

- `cluster/`: [`cluster.sh`](cluster/cluster.sh) and [`k3d-config.yaml`](cluster/k3d-config.yaml)
  manage the repository's `dev` and `verify` k3d clusters;
  [`install-component.sh`](cluster/install-component.sh) installs Flux and verifies reconciled OCI
  digests using `FLUX_BOOTSTRAP_MANIFEST` and `FLUX_SYNC_PATH`;
  [`verify-upgrade.sh`](cluster/verify-upgrade.sh) verifies in-place OCI self-upgrades and
  Server-Side Apply bootstrap recovery on `verify`.
- `oci/`: [`oci.sh`](oci/oci.sh) pushes `rendered/` reproducibly with `cur8s.io/*` annotations to
  local or remote registries, checks push authentication, and inspects/verifies published OCI
  manifests via `oras`.
- `release/`: [`git.sh`](release/git.sh) and [`github.sh`](release/github.sh) implement Git
  release-tag and GitHub Release preflight, publication, and verification helpers invoked by the
  `release:*` tasks.

See the [Bash script standard](../docs/standards/bash-script-standard.md) for conventions,
[Repository and build pipeline](../docs/architecture/02-repository-and-build.md#verification-and-its-boundaries)
for verification boundaries, and [Release pipeline](../docs/architecture/03-release-pipeline.md)
for publication invariants.
