# Journal

## Purpose

This document records accomplishments, decisions, and learning over time, explaining what
changed and why it mattered. It preserves the story of progress as [Areas](areas.md) and
[Iteration](iteration.md) evolve. Design and research outcomes count alongside implemented features.

## Format

Months use H2 headings. Each entry uses an H3 heading with a date and short descriptive title,
followed by concise bullets about accomplishments, decisions, and learning. Include commits,
work notes, or other evidence when useful. Horizontal rules separate months. Draft entries retain
"Draft" in the heading until reviewed.

An iteration closeout entry summarizes the week's results and learning, followed by a shell
code block that retrieves its final committed account. Use the commit containing that account,
before the completed weekly section was removed from the rolling document:

```shell
git show <commit-id>:work/roadmap/iteration.md
```

---

## November 2026

### 2026-11-26 — Standardize mise configuration and task scripts (Draft)

- **Accomplishments:** Reviewed and standardized every mechanical aspect of `mise.toml`,
  `mise.lock`, and the bash scripts under `.mise/`, applied the conventions across the repository
  (commits `2988bdd` through `7640762`), and published durable standards in
  [Mise standard](../../docs/standards/mise-standard.md) and
  [Bash script standard](../../docs/standards/bash-script-standard.md). Wired both standards into
  [docs/README.md](../../docs/README.md) and [AGENTS.md](../../AGENTS.md), and aligned
  [Local development](../../docs/how-to/00-local-development.md).
- **Key decisions:**
  - Consolidated tasks into five zero-argument namespaces (`upstream:`, `build:`, `dev:`,
    `verify:`, `release:`) with file tasks under `.mise/tasks/` and standalone executed helpers
    under `.mise/cluster/` (`cluster.sh`, `install-component.sh`, `push-artifact.sh`,
    `k3d-config.yaml`).
  - Kept task scripts strictly linear (no functions, `case`, or `trap`); drove component-specific
    cluster wiring through `FLUX_BOOTSTRAP_MANIFEST` and `FLUX_SYNC_MANIFESTS` in `mise.toml`.
  - Pinned Kubernetes/pipeline tools plus `shellcheck` with literal versions locked across four
    platforms in `mise.lock` (backend priority: default registry → `github:` → digest-pinned
    `docker run`); left host utilities (`docker`, `git`, `bash`, `curl`, `openssl`, `jq`) on the
    host.
  - Disambiguated registry and URL naming (`RELEASE_REGISTRY`, `registry_container`,
    `registry-host-address` / `registry-cluster-address`, `oci_repository_url` vs. `artifact_url`,
    `UPSTREAM_PROJECT`) and simplified `install-component.sh` to a single `dev|verify` argument.
  - Kept local k3d cluster names deterministic (`<component>-dev`, `<component>-verify`) under the
    single-checkout assumption, with `switchCurrentContext: false` and no host-specific registry
    mirrors.
- **Learning:** Keeping `mise-standard.md` and `bash-script-standard.md` free of both Bash 101
  boilerplate and Cur8s-specific lifecycle/k3d architecture keeps them short, non-obvious, and
  reusable across repositories.
- **Verification:** `bash -n .mise/cluster/*.sh .mise/tasks/*/*`,
  `mise exec -- shellcheck .mise/cluster/*.sh .mise/tasks/*/*` (0 warnings), `mise run dev:update`
  against `flux-dev`, `mise run verify:run` (fresh drift check, `flux-verify` bootstrap,
  reconciliation to Ready on `verify@sha256:...`, and cluster cleanup), and `git diff --check` all
  passed.
- **Handoff:** Historical cross-repo lifecycle proposals under
  [Design cross-repo patterns for non-Flux components](../parked/design-cross-repo-component-lifecycle/overview.md)
  still need reconciling with the settled five-namespace task layout when that parked work resumes.

### 2026-11-26 — Adopt capability naming and independent SemVer (Draft)

- **Accomplishments:** Switched the package identity from `flux` to the `gitops` capability name
  (`ghcr.io/cur8s/gitops`), replaced upstream-derived `CUR8S_REVISION` versioning in `mise.toml`
  with an explicitly authored independent SemVer (`0.1.0`) validated via `CUR8S_TAG`, updated
  deploy overlay labels (`cur8s.io/component: gitops`) and sync manifests (`OCIRepository/gitops`,
  `Kustomization/gitops`), re-rendered `artifacts/rendered/`, renamed the GitHub repository from
  `cur8s/flux` to `cur8s/gitops`, and updated durable documentation across `README.md`,
  `docs/product/`, `docs/architecture/`, `docs/how-to/00-local-development.md`,
  `docs/user-guide.md`, and `docs/standards/repository-entry-files-standard.md` (commits `05f3ca1`,
  `080b3fa`, `fd7572b`).
- **Key decisions:**
  - Confirmed via GitHub API (`404`) that no package had been published to `ghcr.io/cur8s/flux`, so
    no legacy OCI tag migration was needed.
  - Started `gitops` at bare pre-1.0 SemVer `0.1.0` (`CUR8S_VERSION = "0.1.0"`, validated by
    derived `CUR8S_TAG` per `MISE-004`) until release hardening completes.
  - Kept `cur8s.io/release-descriptor/v1` and internal `upstream/flux.yaml` /
    `artifacts/rendered/deploy/flux.yaml` filenames unchanged while renaming the package and GitHub
    repository to `gitops`.
  - Recorded the eight agreed Cur8s capability package names (`gitops`, `certificates`, `secrets`,
    `gateway`, `postgres`, `metrics`, `logging`, `grafana`) and carried the independent SemVer
    rationale (rejected alternatives, compatibility-contract bump policy, and provenance/BOM
    trade-offs) into
    [Publication and self-management](../../docs/architecture/03-publication-and-self-management.md#version-identity-and-immutable-publication).
- **Verification:** `git diff --check`, `bash -n .mise/cluster/*.sh .mise/tasks/*/*`,
  `mise exec -- shellcheck .mise/cluster/*.sh .mise/tasks/*/*`, `MISE-004` malformed-version
  rejection check (`v0.1.0`), `mise run dev:create` / `dev:status` / `dev:reconcile` /
  `dev:delete` (confirming `gitops-dev`, `OCIRepository/gitops`, `Kustomization/gitops`, and
  `cur8s.io/component=gitops` on all three controllers), and `mise run verify:run` passed on
  `05f3ca1`; `mise run build:render` and `git diff --check` passed after updating repo URLs in
  `080b3fa`; trailing-whitespace check passed on docs-only `fd7572b`.
- **Original proposal:** The unedited versioning proposal removed with
  `work/todo/1-adopt-capability-naming-and-semver/` remains in Git history:

```shell
git show fd7572b:work/todo/1-adopt-capability-naming-and-semver/versioning-proposal.md
```

### 2026-11-26 — Move self-management Kustomization out of the package (Draft)

- **Accomplishments:** Removed `sync.yaml` from `src/config/` and `artifacts/rendered/` (stopping
  `.mise/tasks/build/render` from copying it), relocated this repository's local dev/verify
  self-management `Kustomization` to [`test/sync.yaml`](../../test/sync.yaml) (with
  [`test/README.md`](../../test/README.md) and `FLUX_SYNC_MANIFESTS = "test/sync.yaml"` in
  `mise.toml`), added an explicit Flux CRD `Established` readiness check
  (`kubectl wait crd -l app.kubernetes.io/part-of=flux --for=condition=Established --timeout=2m`)
  to [`.mise/cluster/install-component.sh`](../../.mise/cluster/install-component.sh), rewrote
  [User guide](../../docs/user-guide.md) with a complete copy-and-paste production bootstrap path,
  and updated durable documentation across `src/README.md`, `docs/README.md`,
  `docs/product/01-pre-rendered-manifests.md`, `docs/how-to/00-local-development.md`, and
  `docs/architecture/` (commit `ce5a6c7`).
- **Key decisions:**
  - Placed the repo-local dev/verify sync fixture at `test/sync.yaml` (rather than
    `.mise/cluster/sync.yaml`) so `.mise/cluster/` stays identical across component repositories.
  - Kept the production self-management manifest (`OCIRepository` + `Kustomization`) as a
    documented copy-and-paste example in [User guide](../../docs/user-guide.md) only, rather than
    publishing a third release asset.
  - Used `kubectl wait crd -l app.kubernetes.io/part-of=flux --for=condition=Established` in
    `install-component.sh` so all Flux CRDs installed by `FLUX_BOOTSTRAP_MANIFEST` are established
    before any Flux custom resources are applied, while keeping the helper identical across
    component repositories.
- **Verification:** `mise run build:render`, `bash -n .mise/cluster/*.sh .mise/tasks/*/*`,
  `mise exec -- shellcheck .mise/cluster/*.sh .mise/tasks/*/*` (0 warnings), `git diff --check`,
  `mise run dev:create` / `dev:update` / `dev:status` / `dev:delete`, and `mise run verify:run` on
  committed `ce5a6c7` (fresh drift check, `gitops-verify` bootstrap with all 10 Flux CRDs
  `Established` and all 3 controllers `Available`, reconciliation to `Ready` on
  `verify@sha256:e63d2842`, and cluster cleanup) all passed.
- **Original proposal:** The unedited Flux bootstrap proposal removed with
  `work/todo/2-move-self-management-to-consumer/` remains in Git history:

```shell
git show ce5a6c7:work/todo/2-move-self-management-to-consumer/flux-bootstrap-proposal.md
```

### 2026-11-26 — Clarify the Notification Receiver contract (Draft)

- **Accomplishments:** Resolved the Notification Controller `Receiver` contract and updated
  [Constrained Flux installation](../../docs/product/02-constrained-flux-installation.md),
  [Product README](../../docs/product/README.md), [Documentation strategy](../../docs/README.md),
  and [User guide](../../docs/user-guide.md) (commit `62b51b4`).
- **Key decisions:**
  - Kept the upstream `notification-controller` surface (`Receiver` CRD, `webhook-receiver`
    ClusterIP Service, and `allow-webhooks` NetworkPolicy) unmodified; upstream unconditionally
    registers `ReceiverReconciler` and starts its port `9292` webhook server with no disable flag.
  - Documented both outgoing reporting (`Alert`, `Provider`) and incoming webhooks (`Receiver`) as
    optional operator opt-ins: the package configures none of them and does not expose
    `webhook-receiver` outside the cluster.
  - Clarified that webhook-triggered reconciliation of already-declared resources is compatible with
    Cur8s' model, contrasting it explicitly with the excluded Image Reflector and Image Automation
    controllers (which discover versions and rewrite configuration).
- **Verification:** `git diff --check` and `git diff --cached --check` passed; verified no remaining
  unresolved contract references, trailing whitespace, or `work/` boundary violations in `README.md`
  and `docs/`. No manifests or overlays changed.

### 2026-11-26 — Pin the Kubernetes test runtime (Draft)

- **Accomplishments:** Pinned the local `dev` and `verify` Kubernetes test runtime to the latest
  reviewed GA patch of the current Kubernetes GA N-1 minor (`KUBERNETES_VERSION = "1.36.6"`,
  derived `K3S_IMAGE = "rancher/k3s:v1.36.6-k3s1"`, matching `kubectl` pin across all four
  `mise.lock` platforms), passed `--image "$K3S_IMAGE"` explicitly in
  [`.mise/cluster/cluster.sh`](../../.mise/cluster/cluster.sh), added client/server version
  assertions after cluster creation, added `flux check --pre` in
  [`.mise/cluster/install-component.sh`](../../.mise/cluster/install-component.sh), and documented
  the compatibility contract, verification boundary, and runtime advance procedure in
  [User guide](../../docs/user-guide.md#kubernetes-compatibility),
  [Architecture overview](../../docs/architecture/00-overview.md#verification-responsibilities),
  [Publication and self-management](../../docs/architecture/03-publication-and-self-management.md#verification-scope-and-remaining-publication-work),
  and [Local development](../../docs/how-to/00-local-development.md#advance-the-kubernetes-test-runtime)
  (commits `9999769`, `8fed67b`).
- **Companion `mise.toml` and metadata cleanups:** While wiring the pin, simplified and clarified
  `mise.toml` and cross-repo metadata conventions (commits `8932ce6`, `d9627ec`, `0d2e08f`,
  `44beeae`, `eb9c7d3`, `9f6bf53`):
  - Replaced bare `UPSTREAM_PROJECT` with full URL `UPSTREAM_SOURCE` (updating `cur8s.yaml` to
    `upstream.source` and OCI/Kustomization annotations to `cur8s.io/upstream-source`).
  - Renamed component-scoped variables (`CUR8S_COMPONENT`, `CUR8S_VERSION`, `CUR8S_SOURCE`,
    `CUR8S_DOCS`) to `COMPONENT_*` and renamed `RELEASE_REGISTRY` to `CUR8S_REGISTRY` so
    `CUR8S_*` stays reserved for org-wide values.
  - Renamed `FLUX_SYNC_MANIFESTS` to `FLUX_SYNC_PATH` to clarify it takes a single repo file or
    directory path.
  - Simplified `[env]` by grouping raw inputs linearly above derived templates, removing inline
    Tera `throw(...)` validation conditionals and `COMPONENT_TAG` (`MISE-004`), and moving
    `[tools]` after `[env]` so `flux2` and `kubectl` reference `{{ env.UPSTREAM_VERSION }}` and
    `{{ env.KUBERNETES_VERSION }}` directly (`MISE-003`).
- **Key decisions:**
  - Selected Kubernetes `1.36.6` rather than the `1.35.x` example from the earlier plan because
    Kubernetes `1.37` reached GA on 2026-08-26 (making `1.36` the current GA N-1 minor) and Flux
    `v2.9.0` supports Kubernetes `1.34`–`1.36`.
  - Placed both the client/server version assertion and `flux check --pre` in the shared
    `.mise/cluster/` helpers so both `dev:create` and `verify:run` enforce the same runtime checks.
  - Kept the Kubernetes runtime advance procedure in
    [Local development](../../docs/how-to/00-local-development.md#advance-the-kubernetes-test-runtime)
    rather than introducing a new `CONTRIBUTING.md`.
- **Verification:** Verified `rancher/k3s:v1.36.6-k3s1` publishes both `linux/amd64` and
  `linux/arm64` via `docker manifest inspect`; verified `mise lock`, `mise install`, `mise env`,
  `mise run upstream:check`, `mise run build:render`, `bash -n`, `shellcheck` (0 warnings),
  `git diff --check`, and full `mise run verify:run` (confirming `client=v1.36.6`,
  `server=v1.36.6+k3s1`, `flux check --pre` passed, Flux bootstrap, OCI push, self-management
  `Ready`, and cluster cleanup).
- **Deferred:** Testing the pinned `rancher/k3s` image on GitHub Actions `linux/amd64` runners
  remains parked in [Finalize the CI workflows](../parked/finalize-ci-workflows/overview.md) until
  live CI workflows are restored.

### 2026-11-27 — Bump Flux to v2.10.1 (Draft)

- **Accomplishments:** Advanced `UPSTREAM_VERSION` from `2.9.0` to `2.10.1` in `mise.toml` (updating
  derived `UPSTREAM_TAG` and the single-sourced `flux2` pin), refreshed `mise.lock` across all four
  locked platforms (`linux-x64`, `linux-arm64`, `macos-x64`, `macos-arm64`), re-fetched
  `upstream/flux.yaml`, regenerated `artifacts/rendered/deploy/flux.yaml` and
  `artifacts/rendered/cur8s.yaml`, and updated the documented Flux version and Kubernetes
  compatibility range (`1.35`–`1.37`) in
  [User guide](../../docs/user-guide.md#kubernetes-compatibility) and
  [Publication and self-management](../../docs/architecture/03-publication-and-self-management.md#verification-scope-and-remaining-publication-work)
  (commit `6c53534`).
- **Key decisions:**
  - Advanced to Flux `v2.10.1` (latest stable, released 2026-11-20) rather than stopping at `v2.9.6`
    once `upstream:check` reported `v2.10.1`; `v2.10.1` supports Kubernetes `1.35`–`1.37`, keeping
    the pinned `1.36.6` GA N-1 test runtime within range.
  - Kept `COMPONENT_VERSION` at `0.1.0` because no package release has been tagged or published yet.
- **Upstream changes observed:** Controller images updated (`source-controller` `v1.10.2`,
  `kustomize-controller` `v1.10.2`, `notification-controller` `v1.10.1`); `allow-webhooks`
  `NetworkPolicy` narrowed to port `9292`; `serviceaccounts/token` removed from default
  `crd-controller-flux-system` `ClusterRole`; HTTPS port `443` added to controller Services
  (RFC-0014 SPIFFE mTLS); `source-controller` health probe switched from `http` to `healthz`;
  Notification `Alert` and `Provider` CRDs gained `v1` alongside `v1beta3`.
- **Verification:** `mise lock`, `mise install`, `mise run upstream:check` (`up to date`),
  `mise run upstream:fetch`, `mise run build:render`, `git diff --check`,
  `mise run dev:create` / `dev:status` / `dev:delete` on pinned `v1.36.6+k3s1` (`flux check --pre`
  passed against `>=1.35.0-0`, all 10 CRDs `Established`, all 3 controller Deployments `Available`,
  `OCIRepository/gitops` and `Kustomization/gitops` `Ready`), and owner-verified
  `mise run verify:run` on committed `6c53534` all passed.

### 2026-11-28 — Harden OCI packaging and release publication (Draft)

- **Accomplishments:** Hardened OCI packaging and release publication end-to-end and published the
  repository's first live `v0.1.0` release across Git, GHCR, and GitHub Releases (commits
  `c3e2f22`, `f57cccd`, `c8be2e6`, `880581d`, `01cca0a`, `5ba00d4`, `2964c64`):
  - Removed `cur8s.yaml` from `build:render` and `artifacts/rendered/`, dropped the unused
    `/artifacts/oci/` placeholder, added derived `COMPONENT_TAG = "v{{ env.COMPONENT_VERSION }}"`
    in `mise.toml`, aligned `cur8s.io/version` with `COMPONENT_TAG`, and pinned `oras = "1.4.0"`
    across all four `mise.lock` platforms.
  - Made OCI packaging byte-for-byte reproducible (`flux push artifact --reproducible --output=json`
    with canonical `--source="$COMPONENT_SOURCE"` and `--revision` preferring `COMPONENT_TAG` over
    the current branch), unified OCI push, auth preflight, immutability check, and post-publish
    verification under [`.mise/oci/oci.sh`](../../.mise/oci/oci.sh), and asserted in
    [`.mise/cluster/install-component.sh`](../../.mise/cluster/install-component.sh) that both
    `OCIRepository.status.artifact.revision` and `Kustomization.status.lastAppliedRevision` match
    `<tag>@<pushed_digest>`.
  - Replaced monolithic `release:publish` with strictly ordered single-system tasks
    (`release:cut`, `release:publish:git`, `release:publish:oci`, `release:publish:gh`) backed by
    [`.mise/release/git.sh`](../../.mise/release/git.sh) and
    [`.mise/release/github.sh`](../../.mise/release/github.sh), plus top-level dry-run/read-only
    auth preflight tasks (`auth:check:git`, `auth:check:oci`, `auth:check:gh`) wired into each
    publish task.
  - Updated durable docs and standards: [Mise standard](../../docs/standards/mise-standard.md),
    [Bash script standard](../../docs/standards/bash-script-standard.md),
    [`.mise/README.md`](../../.mise/README.md), [User guide](../../docs/user-guide.md),
    [Architecture overview](../../docs/architecture/00-overview.md),
    [From source to artifact](../../docs/architecture/01-source-to-artifact.md),
    [Artifact contents and metadata](../../docs/architecture/02-artifact-contents-and-metadata.md),
    [Publication and self-management](../../docs/architecture/03-publication-and-self-management.md),
    and [Local development](../../docs/how-to/00-local-development.md).
- **Key decisions:**
  - Dropped `cur8s.yaml` and `upstream.digest`; release metadata lives in `mise.toml` and
    `cur8s.io/*` OCI manifest annotations (surfaced in-cluster via `OCIRepository.status.artifact`).
  - Standardized `v`-prefixed SemVer (`vX.Y.Z`) across Git tags, GitHub Releases, OCI release tags,
    and `cur8s.io/version` while keeping fixed `dev` and `verify` tags on disposable k3d registries.
  - Selected `flux push artifact --reproducible` directly from `artifacts/rendered/` rather than an
    on-disk `artifacts/oci/` layout, after empirically verifying identical digests across branch and
    detached-tag checkouts and differing file `mtime`s.
  - Deferred keyless OIDC Cosign signing (`release:sign:oci` and `cosign` pin) to
    [Finalize the CI workflows](../parked/finalize-ci-workflows/overview.md) rather than mixing
    CI-only signing into this change.
  - Unified OCI push and verification in `.mise/oci/oci.sh` so writer and verifier share the same
    annotation/revision contract, and added `auth:check:{git,oci,gh}` dry-run/read-only preflights
    after hitting a `write:packages` scope failure on GHCR post-`verify:run`.
- **Verification:** `bash -n`, `shellcheck` (0 warnings), `git diff --check`, relative link checks,
  local throwaway Git/bare-origin + ephemeral `registry:2` helper tests (confirming identical
  reproducible digests, immutability refusals, annotation verification, and zero-write `check-auth`),
  `mise run verify:run`, live `auth:check:{git,gh,oci}`, and live production publication of
  `v0.1.0` (`5ba00d4`) across `origin`, `oci://ghcr.io/cur8s/gitops:v0.1.0@sha256:ca80bb2f2936997757891fbc96e13a1d7d035810c3cee783edc499600f6b0514`
  (matching the local k3d `verify:run` digest byte-for-byte), and GitHub Release `v0.1.0` with
  byte-verified `install.yaml`.
- **Deferred:** Keyless OIDC Cosign signing (`release:sign:oci`) and `.github/workflows/` CI/release
  automation remain parked in
  [Finalize the CI workflows](../parked/finalize-ci-workflows/overview.md).

### 2026-11-29 — Add upgrade and recovery verification (Draft)

- **Accomplishments:** Extended end-to-end verification beyond fresh bootstrap to test in-place OCI
  self-upgrades and Server-Side Apply bootstrap recovery on the disposable `verify` cluster, added
  read-only multi-channel release inspection tasks, and proved a real Flux minor-version upgrade
  from published `v0.1.0` (`v2.9.6`) to `v2.10.1` (commits `3dfb7ec`, `9e7891b`, `fb62769`,
  `64c20bc`, `0d2f0a2`):
  - Added read-only release history tasks (`release:status` and `release:list:{git,oci,gh}`) backed
    by `list-tags` / `list-releases` in [`.mise/release/git.sh`](../../.mise/release/git.sh),
    [`.mise/oci/oci.sh`](../../.mise/oci/oci.sh), and
    [`.mise/release/github.sh`](../../.mise/release/github.sh) (`3dfb7ec`, `fb62769`).
  - Re-cut and published `v0.1.0` on Flux `v2.9.6` (`9e7891b`, latest `2.9.x` patch before `2.10`)
    so the repository has a real published pre-`2.10` release tag baseline for upgrade testing.
  - Extended [`.mise/oci/oci.sh`](../../.mise/oci/oci.sh) `push` with optional `[artifact_dir]` and
    `[revision]` arguments (preserving default behavior for all existing callers) and implemented
    standalone `mise run verify:upgrade` backed by
    [`.mise/cluster/verify-upgrade.sh`](../../.mise/cluster/verify-upgrade.sh) (`64c20bc`).
  - Updated durable documentation: [User guide](../../docs/user-guide.md) (roll-forward /
    no-downgrade **Rollback policy** and `--force-conflicts` in **Recovery** step 1),
    [Publication and self-management](../../docs/architecture/03-publication-and-self-management.md)
    (`## Verification scope`), [Local development](../../docs/how-to/00-local-development.md), and
    [`.mise/README.md`](../../.mise/README.md).
  - Bumped `UPSTREAM_VERSION` back to `2.10.1` across `mise.toml`, `mise.lock` (all four platforms),
    `upstream/flux.yaml`, `artifacts/rendered/deploy/flux.yaml`, and Kubernetes compatibility docs
    (`1.35`–`1.37`) (`0d2f0a2`).
- **Key decisions:**
  - Kept `verify:upgrade` as a standalone task alongside `verify:run` rather than folding it into
    `verify:run`, keeping fresh-install and `VERIFY_DIGEST_FILE` release verification fast and
    separate.
  - Kept a single-version working tree (`artifacts/rendered/` holds only the current version),
    extracting the baseline via `git archive` from the previous `vX.Y.Z` Git release tag (excluding
    `COMPONENT_TAG`, falling back to `COMPONENT_TAG` when no earlier tag exists, with
    `VERIFY_BASELINE_REF` override) and pushing local `:from` / `:to` tags to `gitops-verify`'s
    disposable registry.
  - Documented roll-forward / no-downgrade as the rollback policy (Kubernetes does not safely
    downgrade CRD schemas or stored API versions) and kept multi-hop historical Flux matrices and
    older toolchain pins out of scope.
- **Learning:**
  - The first live `verify:upgrade` run caught a real Server-Side Apply conflict in the documented
    recovery procedure: once `kustomize-controller` takes over self-management, bare
    `kubectl apply --server-side -f install.yaml` fails with field-manager conflicts against
    `kustomize-controller` on `ResourceQuota/critical-pods-flux-system` (`.spec.hard.pods`) and all
    three controller Deployments (`limits.cpu`, `GOMEMLIMIT`, `RUNTIME_NAMESPACE`). Adding
    `--force-conflicts` to recovery allows `install.yaml` to reapply cleanly, and reconciling
    `Kustomization/gitops` afterward proves Flux reclaims ownership without drift.
- **Verification:** `bash -n`, `mise exec -- shellcheck` (0 warnings), `git diff --check`,
  `mise tasks`, live `mise run release:status` / `release:list:oci`, live `mise run verify:upgrade`
  across three baselines on pinned `v1.36.6+k3s1` (`v0.1.0 → v0.1.0/v2.9.6`, real patch upgrade
  `VERIFY_BASELINE_REF=fd1f1ba` `v2.9.0 → v2.9.6`, and real minor upgrade
  `v0.1.0/v2.9.6 → HEAD/v2.10.1` converging on `to@sha256:9c9c39b7...` with all three controllers
  `Available` at `v2.10.1` and SSA recovery + Flux reclaim passing), and live `mise run verify:run`
  on `0d2f0a2` (matching digest `sha256:9c9c39b7e8880659d8efc9e76257a39964d9f187e8ec4b93319b9efd623d8772`)
  all passed with cluster cleanup.
- **Handoff:** Cutting and publishing the next package release shipping Flux `v2.10.1` (bumping
  `COMPONENT_VERSION` in `mise.toml`) remains for the owner when ready.

---

## December 2026

### 2026-12-01 — Rebuild docs as product, architecture, how-to, and standards (Draft)

- **Accomplishments:** Completed the documentation rebuild from flat `docs/` files into the four
  category directories (`product/`, `architecture/`, `how-to/`, `standards/`), retired the last
  remaining flat guide (`docs/user-guide.md`), and aligned all navigation, architecture diagrams,
  how-to guides, and script comments with the settled package contract (initial category build in
  `2b4e985`..`d699fc4`; final rebuild, refinement, and companion cleanups in
  `fe8a992`..`6435359`):
  - **Product ([`docs/product/`](../../docs/product/README.md)):** Polished
    [Vision](../../docs/product/00-vision.md),
    [Pre-rendered manifests](../../docs/product/01-pre-rendered-manifests.md), and
    [Constrained Flux installation](../../docs/product/02-constrained-flux-installation.md)
    (renamed from `02-the-opinion.md`), and added
    [Kubernetes API only](../../docs/product/03-kubernetes-api-only.md) and
    [Independent versioning](../../docs/product/04-independent-versioning.md) (`feb287a`..`306bd23`).
  - **Architecture ([`docs/architecture/`](../../docs/architecture/README.md)):** Reorganized the
    collection along the forward delivery pipeline into six focused docs with matching Mermaid
    flowcharts:
    [Pipeline overview](../../docs/architecture/00-pipeline-overview.md),
    [Fetch and render](../../docs/architecture/01-fetch-and-render.md),
    [Verification](../../docs/architecture/02-verification.md),
    [Release artifacts](../../docs/architecture/03-release-artifacts.md),
    [Publishing releases](../../docs/architecture/04-publishing-releases.md), and
    [Bootstrap](../../docs/architecture/05-bootstrap.md) (`05992d3`..`5da8c78`, `6435359`).
  - **How-to ([`docs/how-to/`](../../docs/how-to/README.md)):** Retired `docs/user-guide.md` into
    [Install and operate](../../docs/how-to/00-install-and-operate.md) (`fe8a992`), ordered it
    ahead of [Local development](../../docs/how-to/01-local-development.md) (`345c083`), and
    corrected operator and release procedures (`6435359`).
  - **Standards & entry files ([`docs/standards/`](../../docs/standards/README.md)):** Added
    `docs/standards/README.md` (`fe8a992`), aligned [docs/README.md](../../docs/README.md),
    [README.md](../../README.md), [AGENTS.md](../../AGENTS.md), and all directory READMEs
    (`0305acd`), and updated stale helper-script comments (`8452deb`).
  - **Companion verification simplification:** Removed implicit `upstream:fetch` and `build:render`
    Git-diff checks from `verify:*` (`c5d6c55`) and renamed `verify:run` to `verify:install`
    (`4b0bf2a`) to match the simplified pipeline documented in
    [Verification](../../docs/architecture/02-verification.md).
- **Key decisions:**
  - Dropped boilerplate `> [!NOTE]` purpose callouts from category documents in favor of flat,
    direct opening paragraphs (a deliberate evolution from the original `plan.md` default, applied
    across `docs/` in `0305acd` and earlier commits).
  - Kept short conceptual docs in `docs/product/` and `docs/architecture/` as single-H1 flowing
    prose with one authoritative home per subject; reserved *"pipeline"* for the 4-stage delivery
    pipeline in [Pipeline overview](../../docs/architecture/00-pipeline-overview.md).
  - Carried both required durable facts from the todo overview into the live docs: zero
    pre-existing secrets / no `imagePullSecret`s in
    [Bootstrap](../../docs/architecture/05-bootstrap.md) and green end-to-end verification before
    publishing in [Publishing releases](../../docs/architecture/04-publishing-releases.md).
  - Ordered `docs/how-to/` for operators first (`00-install-and-operate.md`) followed by
    contributors (`01-local-development.md`), matching the reading path in `README.md`.
- **Learning:** Auditing the architecture docs end-to-end exposed unnecessary implicit fetch/render
  checks inside `verify:*` and an unclear task name (`verify:run`), making it cleaner to simplify
  the verification tasks alongside the docs rather than documenting accidental complexity.
- **Verification:** Verified zero broken relative Markdown links across `README.md`, `AGENTS.md`,
  `docs/`, `scripts/`, `.mise/`, `src/`, and `test/`; verified zero `work/` reference-boundary
  violations outside `work/` and no remaining references to retired flat docs (`user-guide.md`,
  `vision.md`, `architecture.md`, or superseded architecture/how-to filenames); verified `bash -n`
  and pinned `mise exec -- shellcheck` (0 warnings) across `.mise/tasks/` and `scripts/` after the
  companion task and comment updates (`4b0bf2a`, `8452deb`).
- **Preserved sources:** The todo's working notes and preserved source snapshots (original `flux/`
  docs and monorepo RFCs) removed with `work/todo/8-rebuild-docs-by-category/` remain in Git
  history:

```shell
git show 6435359:work/todo/8-rebuild-docs-by-category/sources/README.md
```
