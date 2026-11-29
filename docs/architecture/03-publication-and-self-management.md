# Publication and self-management

> [!NOTE]
> Read this document to understand the release contract, monotonic release pipeline, partial-failure
> recovery, and how Flux takes over its own installation.

The [overview](00-overview.md) defines package and consumer responsibilities.
[From source to artifact](01-source-to-artifact.md) explains rendering, and
[Artifact contents and metadata](02-artifact-contents-and-metadata.md) identifies the payload and
its publication metadata. This document connects that payload to a release and a running cluster.

## Release contract and publication pipeline

A release publishes two matching distribution forms built from the exact same committed bytes:

| Form | Contract | Implementation |
| --- | --- | --- |
| OCI artifact | Immutable versioned payload at `oci://ghcr.io/cur8s/gitops:vX.Y.Z`, consumed during normal reconciliation. | [`release:publish:oci`](../../.mise/tasks/release/publish/oci) verifies the tagged checkout against `origin`, checks GHCR absence via `oras`, runs `verify:run` to capture `tested_digest`, pushes reproducibly via `flux push artifact --reproducible`, and verifies remote digest and `cur8s.io/*` annotations via `oras`. |
| `install.yaml` release asset | Static controller installation for bootstrap or recovery before Flux can reconcile itself. | [`release:publish:gh`](../../.mise/tasks/release/publish/gh) verifies the tagged checkout against `origin` and the published GHCR artifact via `oras`, checks GitHub Release absence via `gh`, creates release `vX.Y.Z` attaching `rendered/deploy/flux.yaml` as `install.yaml` with the verified OCI digest and `install.yaml` SHA-256 in the notes, and downloads `install.yaml` to verify a byte-for-byte match. |

Both channels consume `rendered/deploy/flux.yaml` directly; publication never renders a
separate installation for either channel. All preflight, verification, and publication logic lives
in runner-agnostic `mise` tasks so laptop runs and GitHub Actions workflows execute the exact same
sequence.

### Ordered single-system release steps

Cutting and publishing a release is split into strictly ordered tasks, each owning one system and
verifying the preceding step's remote state:

1. **[`release:cut`](../../.mise/tasks/release/cut):** Validates `COMPONENT_VERSION` is valid
   `MAJOR.MINOR.PATCH` SemVer, confirms `COMPONENT_TAG` (`vX.Y.Z`) does not exist locally or on
   `origin`, requires either a clean working tree or only `mise.toml` modified, runs full drift and
   e2e verification (`mise run verify:run`), and—only on pass—commits `mise.toml` (when modified, as
   `chore(release): vX.Y.Z`) and creates the local annotated Git tag `vX.Y.Z` without pushing.
2. **[`release:publish:git`](../../.mise/tasks/release/publish/git):** Requires a clean working tree
   with local tag `vX.Y.Z` at `HEAD` and absent on `origin`, checks Git push authentication (also
   runnable standalone via [`auth:check:git`](../../.mise/tasks/auth/check/git)), and pushes the
   release branch and tag atomically (`git push --atomic origin <branch> refs/tags/vX.Y.Z`; if
   detached, confirms `HEAD` is already reachable on `origin` before pushing the tag).
3. **[`release:publish:oci`](../../.mise/tasks/release/publish/oci):** Runs from a clean checkout of
   `vX.Y.Z` matching `origin`, checks push authentication (also runnable standalone via
   [`auth:check:oci`](../../.mise/tasks/auth/check/oci)), refuses if
   `ghcr.io/cur8s/gitops:vX.Y.Z` already exists, runs `verify:run` (asserting Flux reconciled the
   exact pushed digest and recording `tested_digest`), pushes `ghcr.io/cur8s/gitops:vX.Y.Z`, asserts
   `pushed_digest == tested_digest`, and verifies the remote digest and all `cur8s.io/*` +
   `org.opencontainers.image.*` annotations via `oras`.
4. **[`release:publish:gh`](../../.mise/tasks/release/publish/gh):** Runs from a clean checkout of
   `vX.Y.Z` matching `origin`, checks GitHub Release authentication (also runnable standalone via
   [`auth:check:gh`](../../.mise/tasks/auth/check/gh)), verifies GHCR `:vX.Y.Z` already
   exists for `vX.Y.Z@sha1:<HEAD>` with matching annotations, refuses if GitHub Release `vX.Y.Z`
   already exists, creates the release with `install.yaml` and verified OCI digest + `install.yaml`
   SHA-256 in the notes, and verifies the downloaded `install.yaml` byte-for-byte.

Cryptographic signing and provenance attestations are not yet implemented; annotations describe
origin and identity rather than cryptographic signatures.

### Partial-failure recovery

Because each publish task owns one external system, enforces strict immutability, and verifies the
preceding system's remote state before writing, recovering from a failure at any stage is simply
re-running the failed task once the underlying issue (such as credentials or transient network
errors) is resolved:

- Never retag, force-push, or overwrite an already-published Git tag, OCI tag, or GitHub Release.
- If `release:publish:git` succeeded and `release:publish:oci` failed before writing, re-run
  `mise run release:publish:oci`.
- If `release:publish:oci` succeeded and `release:publish:gh` failed before writing, re-run
  `mise run release:publish:gh` (it resolves and re-verifies the existing GHCR digest automatically).
- If a defect is discovered after an external channel has already been written, cut a new patch
  version instead of mutating the published version.

## Version identity and immutable publication

Cur8s distributes each capability as an independently versioned OCI package under
`ghcr.io/cur8s/<name>`, using short capability names rather than upstream product names so Cur8s
package tags are not confused with upstream versions. The eight agreed Cur8s capability package
names are:

| Package (`ghcr.io/cur8s/<name>`) | Capability area |
| --- | --- |
| `gitops` | GitOps reconciliation engine (this package, backed by Flux) |
| `certificates` | Certificate management |
| `secrets` | Secrets management |
| `gateway` | Cluster ingress and gateway |
| `postgres` | PostgreSQL database |
| `metrics` | Metrics collection and storage |
| `logging` | Log collection and storage |
| `grafana` | Dashboards and visualization |

Each capability package carries its own independent `MAJOR.MINOR.PATCH` Semantic Version authored
as `COMPONENT_VERSION` in [`mise.toml`](../../mise.toml), with `COMPONENT_TAG` deriving the
`v`-prefixed external tag (`vX.Y.Z`) used consistently across Git tags, GitHub Releases, OCI tags,
and `cur8s.io/version` (matching `cur8s.io/upstream-version`). Upstream software versions remain
separate provenance metadata (`UPSTREAM_VERSION` / `UPSTREAM_TAG` and `cur8s.io/upstream-version`
OCI annotations). A Cur8s platform release versions a tested combination of exact capability
versions independently through a bill of materials (BOM).

Apply SemVer increments to the Cur8s package's compatibility contract across both upstream and
Cur8s-owned changes:

- **MAJOR:** An incompatible change to the package's documented behavior or interfaces.
- **MINOR:** Backward-compatible new functionality or capabilities.
- **PATCH:** Backward-compatible fixes, packaging corrections, or dependency updates that do not
  introduce new functionality or incompatibility.

An upstream major, minor, or patch designation is a useful signal, not a mechanical rule: the actual
effect on the Cur8s package's compatibility contract determines the bump, and a Cur8s-only change
can trigger any appropriate increment. See [Why independent SemVer](#why-independent-semver) for the
rejected alternatives and trade-offs behind this model.

Once a production version is published, it must keep identifying the same content. Development
tags (`dev` and `verify`) live only in disposable local k3d registries via
[`scripts/oci/oci.sh`](../../scripts/oci/oci.sh); production releases always
target `CUR8S_REGISTRY` at `COMPONENT_TAG` (`vX.Y.Z`) with preflight immutability checks.

## Bootstrap before self-management

Bootstrap establishes Flux without depending on Flux already running. The static installation
contains the namespace, CRDs, permissions, Services, and selected controller Deployments. Once
those controllers and APIs are available, a separate apply attaches the installation to its
declared OCI source.

| Stage | Required state | Current local operation |
| --- | --- | --- |
| Install controllers | The selected Flux installation resources exist in the cluster. | [`scripts/cluster/install-component.sh`](../../scripts/cluster/install-component.sh) (called by [`dev:create`](../../.mise/tasks/dev/create) and [`verify:run`](../../.mise/tasks/verify/run) after `scripts/cluster/cluster.sh create`) applies the locally rendered installation with server-side apply. |
| Establish readiness | Required CRDs and controllers are usable before Flux custom resources are applied. | `scripts/cluster/install-component.sh` waits for Flux CRDs (`app.kubernetes.io/part-of=flux`) to be `Established` and controller Deployments to be `Available`. |
| Declare self-management | A source selects the artifact and a Kustomization selects its installation content. | `scripts/cluster/install-component.sh` pushes the reproducible artifact, creates the local OCI source, and applies the repo-local [`test/sync.yaml`](../../test/sync.yaml) fixture (`FLUX_SYNC_PATH`) after CRD and controller readiness. |
| Verify convergence | The declared artifact is acquired and its installation is healthy. | `scripts/cluster/install-component.sh` waits for `OCIRepository` and `Kustomization` Ready and asserts both converged on `<tag>@<pushed_digest>`. |

The local source uses the disposable cluster's registry and selected test tag. Production source
coordinates, credentials, and the selected release version belong to the consuming cluster
definition. Neither endpoint selection nor registry credentials are embedded in the reusable
controller installation.

Consuming repositories own both the `OCIRepository` and the self-management `Kustomization`
selecting `path: ./deploy` with pruning and health waiting enabled, as explained in the
[overview](00-overview.md#self-management-boundary) and documented in
[Install and operate](../how-to/01-install-and-operate.md). This package does not ship a
self-management manifest; its own
[`test/sync.yaml`](../../test/sync.yaml) fixture is used only by disposable `dev` and `verify`
clusters.

## Operation and recovery after the handoff

After self-management is established, Flux fetches the declared OCI artifact and reconciles its
controller installation. Upgrades change the selected version in the external cluster definition.
Bootstrap YAML is not the normal upgrade mechanism.

If Flux cannot reconcile itself, recovery reapplies the matching static installation and restores
the declared source and self-management configuration. Keeping bootstrap and OCI installation
content aligned prevents the handoff from introducing a separately constructed controller
installation. See [Install and operate](../how-to/01-install-and-operate.md) for the operator
procedures.

## Verification scope

[`verify:run`](../../.mise/tasks/verify/run) captures upstream, renders, and checks agreement with
the committed files before creating a disposable cluster with `scripts/cluster/cluster.sh` and
installing into it with `scripts/cluster/install-component.sh`. That flow creates the cluster from the
explicit `K3S_IMAGE` tag derived from `KUBERNETES_VERSION` in [`mise.toml`](../../mise.toml) (with
`kubectl` pinned to the same version), asserts that both the `kubectl` client and Kubernetes API
server versions match `KUBERNETES_VERSION` (allowing k3s' `+k3s…` suffix), runs `flux check --pre`,
boots Flux, pushes reproducibly to the local registry, declares self-management, waits for Ready
conditions, and asserts that `OCIRepository/gitops` and `Kustomization/gitops` applied the exact
pushed OCI manifest digest. A successful run deletes the cluster; a failed cluster run preserves it
for investigation.

Applying the rendered manifest to a live pinned API server and running Flux's preflight and
readiness checks is the package's Kubernetes compatibility boundary (there is no separate static
schema validator). Upstream Flux owns the supported Kubernetes version range (`1.35`–`1.37` for
`v2.10.1`), while `KUBERNETES_VERSION` pins one explicit GA N-1 e2e target within that range.
[`verify:run`](../../.mise/tasks/verify/run) establishes fresh installation, self-management, and
tested-equals-published OCI digest identity on that selected runtime.

[`verify:upgrade`](../../.mise/tasks/verify/upgrade) reuses the same disposable `verify` cluster to
verify in-place OCI self-upgrades and bootstrap recovery via
[`scripts/cluster/verify-upgrade.sh`](../../scripts/cluster/verify-upgrade.sh). It extracts the
baseline `rendered/` payload (falling back to `artifacts/rendered/` for older release tags) from
the previous Git release tag (or `VERIFY_BASELINE_REF`) with
`git archive` without modifying the working tree, bootstraps that baseline, establishes
self-management on local tag `:from`, pushes the current rendered payload as `:to`, switches
`OCIRepository/gitops` to `:to` and reconciles in place, asserts all three controller Deployments
converge at `UPSTREAM_TAG` without accidental pruning, and finally reapplies
`rendered/deploy/flux.yaml` via server-side apply (`--force-conflicts`) and reconciles
again to verify recovery and field-ownership handback.

The verification path checks Flux CRD `Established` status, controller availability during
bootstrap, source and Kustomization readiness after the handoff, in-place OCI self-upgrade and
bootstrap recovery, and remote OCI / GitHub Release integrity during publication. Package
verification does not cover Flux version downgrades (unsupported), historical multi-hop version
matrices, or every consuming repository's composition or integration with other components.

## Why independent SemVer

Upstream software and Cur8s-maintained manifests, defaults, and integration choices evolve on
different schedules. A Cur8s-only manifest correction needs a new immutable release even when the
bundled upstream version has not changed, and capabilities must evolve independently without forcing
a shared repository-wide version number. Upstream-derived version schemes were evaluated and
rejected:

| Rejected scheme | Example | Why it fails |
| --- | --- | --- |
| Reuse upstream version | `2.7.0` | A Cur8s-only fix has no distinct version without overwriting an immutable release. |
| Fourth numeric component | `2.7.0.1` | Does not conform to SemVer's `MAJOR.MINOR.PATCH` structure. |
| SemVer build metadata | `2.7.0+r.1` | Build metadata does not affect SemVer precedence, and `+` is invalid in OCI tags. |
| Prerelease-style packaging suffix | `2.7.0-r.1`, `v2.9.0-2` | SemVer treats suffixes as prereleases sorting *before* the base version, and subordinates Cur8s' compatibility history to upstream's version. |

The trade-off is that a package version alone no longer reveals the bundled upstream version.
Cur8s accepts that cost by surfacing upstream provenance explicitly in `cur8s.io/*` OCI annotations
(surfaced in-cluster via `OCIRepository.status.artifact.metadata`), maintaining a compatibility
contract per capability, and pinning exact tested combinations in a separate platform BOM.
