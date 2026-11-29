# Plan: Harden OCI packaging and release publication

## Context

### Outcome

Make Cur8s `gitops` releases reproducible, immutable, verified end-to-end, and identical whether
published from a laptop or from GitHub Actions:

- External release tags and OCI version annotations use `v`-prefixed SemVer (`vX.Y.Z`)
  consistently across Git tags, GitHub Releases, OCI tags (`ghcr.io/cur8s/gitops:vX.Y.Z`), and
  `cur8s.io/version` (matching `cur8s.io/upstream-version`), while local disposable k3d
  registries keep fixed `dev` and `verify` tags.
- `cur8s.yaml` is removed from `build:render` and `artifacts/rendered/`; release metadata lives in
  `mise.toml` and `cur8s.io/*` OCI manifest annotations (surfaced in-cluster via Flux
  `Kustomization` -> `OCIRepository.status.artifact`).
- A release-cut `mise` task (`release:cut`) validates `COMPONENT_VERSION` in `mise.toml` (handling
  both an uncommitted `mise.toml` bump and an already-committed first release like `v0.1.0`),
  re-runs build and e2e verification, and—only on pass—commits `mise.toml` (if modified) and
  creates the local annotated Git tag without pushing.
- Publication is split into three strictly ordered, single-system tasks (`release:publish:git` ->
  `release:publish:oci` -> `release:publish:gh`), each verifying the preceding step's remote state
  and refusing to overwrite an already-published version:
  - `release:publish:git` atomically pushes the release commit and tag `vX.Y.Z` to `origin`.
  - `release:publish:oci` operates from a clean tagged checkout (laptop or GitHub Actions),
    verifies `origin` has `vX.Y.Z` at `HEAD`, runs `verify:run` to capture `tested_digest`,
    publishes `ghcr.io/cur8s/gitops:vX.Y.Z`, and verifies remote digest and `cur8s.io/*`
    annotations.
  - `release:publish:gh` operates from a clean tagged checkout (laptop or GitHub Actions),
    verifies GHCR `:vX.Y.Z` exists for `vX.Y.Z@sha1:<HEAD>` with matching annotations, creates
    GitHub Release `vX.Y.Z` with `install.yaml` (exact `artifacts/rendered/deploy/flux.yaml`
    bytes) and the verified OCI digest in the notes, and verifies the downloaded `install.yaml`.
- An optional GitHub Actions OIDC-only keyless Cosign signing task (`release:sign:oci`) signs and
  verifies the published GHCR OCI digest without being required by `release:publish:gh` (refusing
  to run on a laptop so personal emails are never written to the public Rekor log).
- Durable documentation and standards (`MISE-005`, `BASH-005`, local-dev, user guide, and
  architecture docs) match the implemented contract and release workflow.

**Out of scope:** Restoring `.github/workflows/` CI/release workflows stays in
[finalize-ci-workflows](../../parked/finalize-ci-workflows/overview.md) (the runner axis is
orthogonal to this plan).

### Approach

#### Agreed decisions (owner-confirmed)

1. **Runner axis is orthogonal:** All release-cut, preflight, publication, recovery, and
   post-publish verification logic lives in repository `mise` tasks so laptop and GitHub Actions
   runs execute the exact same flow (differing only in trigger and credentials).
2. **Tag & version annotation conventions:**
   - Git tag, GitHub Release tag, remote OCI release tag, and `cur8s.io/version` OCI annotation
     all use `v`-prefixed SemVer (`COMPONENT_TAG = "v{{ env.COMPONENT_VERSION }}"`, e.g.,
     `v0.1.0`), matching `cur8s.io/upstream-version` (`v2.10.1`).
   - Local k3d `dev` and `verify` clusters keep fixed mutable tags (`dev` and `verify`).
3. **High-level 4-step monotonic release pipeline:**
   1. Develop and verify end-to-end locally (`dev:*` / `verify:run`), and commit working changes.
   2. Bump `COMPONENT_VERSION` in one place (`mise.toml`), unless cutting an already-committed
      unreleased version (such as the first release `v0.1.0`).
   3. **`release:cut`** — validates `COMPONENT_VERSION` is valid SemVer, tag `vX.Y.Z` does not
      exist locally or on `origin`, and either only `mise.toml` is modified or the working tree is
      already clean; re-runs drift + e2e verification (`verify:run`); and—only on pass—commits
      `mise.toml` (`chore(release): vX.Y.Z`, when modified) and creates the local annotated Git
      tag `vX.Y.Z` without pushing.
   4. **`release:publish:git`** — verifies clean tree, `HEAD` tagged with `vX.Y.Z`, and remote
      tag doesn't already exist on `origin`; pushes commit and tag atomically
      (`git push --atomic origin "$branch" "$COMPONENT_TAG"` when on a branch, or verifies `HEAD`
      is already on `origin` before pushing the tag if detached).
   5. **`release:publish:oci`** — runs from a clean checkout of tag `vX.Y.Z` (laptop or CI);
      verifies `origin` has `vX.Y.Z` at `HEAD`, refuses if GHCR `:vX.Y.Z` already exists, runs
      `verify:run` to capture `tested_digest` (with `install-component.sh` asserting
      `OCIRepository.status.artifact.digest == pushed_digest`), pushes
      `ghcr.io/cur8s/gitops:vX.Y.Z` via `flux push artifact --reproducible`, and verifies remote
      digest == `tested_digest` + `cur8s.io/*` annotations via `oras`.
   6. **`release:publish:gh`** — runs from a clean checkout of tag `vX.Y.Z` (laptop or CI);
      verifies `origin` has `vX.Y.Z` at `HEAD`, verifies GHCR `:vX.Y.Z` already exists for
      `vX.Y.Z@sha1:<HEAD>` with matching `cur8s.io/*` annotations (via `oras`), refuses if GitHub
      Release `vX.Y.Z` already exists, creates GitHub Release `vX.Y.Z` with `install.yaml` (exact
      `artifacts/rendered/deploy/flux.yaml` bytes) and the verified OCI digest + `install.yaml`
      SHA-256 in the notes, and verifies downloaded `install.yaml` matches byte-for-byte.
   - *Partial-failure recovery:* Because each publish task owns one external system, enforces
     strict immutability, and verifies the preceding system's remote state, recovery from a failure
     at any step is simply re-running that step (no special resume flag or re-running earlier
     steps).
4. **Drop `cur8s.yaml` and `upstream-digest` (not yet executed):** Flux already stamps directly
   applied Kubernetes resources with `kustomize.toolkit.fluxcd.io/{name,namespace}` and surfaces
   OCI revision, digest, and annotations via `OCIRepository.status.artifact`, so `cur8s.yaml` does
   not earn its keep. Also drop `upstream-digest` (redundant with Git commit provenance +
   `cur8s.io/upstream-version`, and single-file hashing does not generalize cleanly to multi-file
   or Helm-chart components like `cert-manager`).
5. **Keep `artifacts/rendered/deploy/flux.yaml` (`path: ./deploy`):** Aligns with the Cur8s
   phase-directory convention (`crds/`, `deploy/`, `finalize/`) established in `monorepo-cur8s` so
   this repository serves directly as the template for `cert-manager` and subsequent capability
   repositories.
6. **Reproducible OCI packaging via `flux push artifact --reproducible` (verified 2026-11-28):**
   Package and push directly from `artifacts/rendered/` using the already-pinned `flux` CLI with
   `--reproducible` and `--output=json`, canonical `--source="$COMPONENT_SOURCE"`, and canonical
   `--revision` (checking exact tag `$COMPONENT_TAG` *before* `git branch --show-current` so
   laptop runs on `main` and CI detached tag checkouts always emit identical `vX.Y.Z@sha1:<sha>`
   and identical OCI digests). Drops the unused `artifacts/oci/` placeholder.
   - *Verified locally against an ephemeral `registry:2` container:* two pushes of
     `deploy/flux.yaml` with different tags (`:verify` vs. `:v0.1.0`), different file `mtime`s
     (`2020-01-01` vs. `2026-05-05`), and a 2-second wall-clock gap produced the exact same
     manifest digest (`sha256:01788a1fcc8208336e4b90af803ed99dc90c172b4284d4cb89cd1bee43ec370b`),
     `org.opencontainers.image.created: 1970-01-01T00:00:00Z`, and native Flux media types.
7. **Publication, inspection, and script organization:**
   - Use **`gh`** as an unmanaged host prerequisite (like `git` and `docker`; pre-installed on
     GitHub Actions runners and managed/authenticated by the developer locally) for GitHub Release
     preflight, creation, `install.yaml` upload, and download verification.
   - Pin **`oras`** in `mise.toml` / `mise.lock` for read-only remote OCI inspection
     (`oras resolve` / `oras manifest fetch`) during immutability preflight, cross-channel
     precondition checks, and post-publish annotation/digest verification.
   - Pin **`cosign`** in `mise.toml` / `mise.lock` for optional keyless Sigstore signing.
   - Keep `.mise/tasks/` scripts linear (`BASH-001`) by placing shared release preflight and
     verification helpers under `.mise/release/` (mirroring `.mise/cluster/`), and update
     `MISE-005`, `BASH-005`, and `00-local-development.md` for nested 3-level task paths
     (`.mise/tasks/release/publish/*`, `.mise/tasks/release/sign/*`).
8. **Optional GitHub Actions OIDC-only Cosign signing (`release:sign:oci`):**
   - Included in this plan as a purely optional standalone task after `release:publish:oci`,
     restricted to GitHub Actions OIDC (`GITHUB_ACTIONS=true`, `ACTIONS_ID_TOKEN_REQUEST_URL`, and
     `GITHUB_WORKFLOW_REF` required; fails fast locally so personal emails are never logged in the
     public Rekor transparency log and all signatures carry the exact repo workflow OIDC identity).
   - Verifies clean tagged checkout matching `origin` and GHCR `:vX.Y.Z` matching
     `vX.Y.Z@sha1:<HEAD>`, refuses if a valid signature for that digest + workflow OIDC identity
     already exists (`cosign verify` pre-check to prevent duplicate signatures and Rekor entries),
     signs the immutable GHCR digest with `cosign sign --yes`, and verifies the signature against
     `https://github.com/${GITHUB_WORKFLOW_REF}` and `https://token.actions.githubusercontent.com`.
   - `release:publish:gh` remains independent of `release:sign:oci` so signing stays strictly
     optional and laptop-only releases remain complete end-to-end.

#### Review points

- **Stop here before editing repository files or removing `cur8s.yaml`:** owner approves the
  settled design in `Approach` and the phases for **Remove `cur8s.yaml` and align version/tag
  metadata**.
- After each milestone completes, stop for review (or proceed through the next approved milestone)
  before moving on.
- Follow repository standards (`docs/standards/mise-standard.md`,
  `docs/standards/bash-script-standard.md`, `docs/how-to/00-local-development.md`) during
  implementation and never commit, push, or publish remotely without explicit owner authorization.

## Milestones

### Remove `cur8s.yaml` and align version/tag metadata

Remove `cur8s.yaml` from rendering and committed artifacts, add `COMPONENT_TAG` (`v`-prefixed) in
`mise.toml`, align `cur8s.io/version` with `COMPONENT_TAG`, and keep local `dev` / `verify`
workflows passing.

Done when:

- `build:render` no longer generates `cur8s.yaml` and `artifacts/rendered/cur8s.yaml` is removed.
- `mise.toml` derives `COMPONENT_TAG = "v{{ env.COMPONENT_VERSION }}"` and `push-artifact.sh` sets
  `cur8s.io/version=${COMPONENT_TAG}` (matching `cur8s.io/upstream-version`).
- `bash -n`, `shellcheck`, `git diff --check`, and `mise run verify:run` pass.

#### Phase 1: Remove `cur8s.yaml` and add `COMPONENT_TAG`

Update rendering and metadata configuration so `artifacts/rendered/` holds only `deploy/flux.yaml`
and `mise.toml` exposes `COMPONENT_TAG`.

- [ ] Add derived `COMPONENT_TAG = "v{{ env.COMPONENT_VERSION }}"` in `mise.toml` (under derived
      environment variables, per `MISE-004`) and update `[env]` comments to remove `cur8s.yaml`.
- [ ] Update `.mise/tasks/build/render` to remove `cur8s.yaml` generation and `openssl` hashing,
      leaving pure `kustomize build` into `artifacts/rendered/deploy/flux.yaml`.
- [ ] Update `.mise/cluster/push-artifact.sh` to guard `COMPONENT_TAG` (per `BASH-002`) and set
      `cur8s.io/version=${COMPONENT_TAG}` (`v0.1.0`), updating comments to remove `cur8s.yaml`.
- [ ] Run `mise run build:render` so `artifacts/rendered/cur8s.yaml` is deleted and confirm
      `artifacts/rendered/deploy/flux.yaml` is byte-identical.

#### Phase 2: Verify local cluster and lint gates

Confirm the rendered tree and local cluster workflows remain green after removing `cur8s.yaml`.

- [ ] Run `bash -n .mise/cluster/*.sh .mise/tasks/*/*` and
      `mise exec -- shellcheck .mise/cluster/*.sh .mise/tasks/*/*`.
- [ ] Run `git diff --check` and inspect `git status` / `git diff` (confirming only `mise.toml`,
      `.mise/tasks/build/render`, `.mise/cluster/push-artifact.sh`, and deleted
      `artifacts/rendered/cur8s.yaml` changed).
- [ ] Run `mise run verify:run` (note: drift check requires `artifacts/rendered/cur8s.yaml`
      deletion to be accounted for — commit or confirm drift behavior with owner before running,
      or verify via `dev:create` + `dev:delete` first if uncommitted).

### Implement reproducible OCI packaging and `release:cut` workflow

Make OCI packaging byte-for-byte reproducible across `verify:run` and `release:publish:oci`, and
add `release:cut` to validate, verify e2e, commit the version bump (when modified), and create the
local annotated tag without pushing.

Done when:

- Repeated OCI builds/pushes from the same committed release state produce identical `sha256:...`
  manifest digests across branch and detached-tag checkouts, and `install-component.sh` asserts
  `OCIRepository.status.artifact.digest == pushed_digest`.
- `release:cut` validates inputs (supporting both an uncommitted `mise.toml` bump and an
  already-committed unreleased version such as `v0.1.0`), re-runs drift and e2e verification,
  commits `mise.toml` when modified, and tags `vX.Y.Z` locally only on pass, never pushing.
- `bash -n`, `shellcheck`, and `mise run verify:run` pass.

### Implement `release:publish:{git,oci,gh}` and optional `release:sign:oci`

Replace the monolithic `release:publish` task with the three runner-agnostic, strictly ordered,
single-system publication tasks plus the optional GitHub Actions OIDC-only Cosign signing task,
using shared helpers under `.mise/release/` to keep `.mise/tasks/` scripts linear (`BASH-001`).

Done when:

- `release:publish:git` verifies clean tree + exact local tag `vX.Y.Z` + absent remote tag, and
  pushes commit + tag atomically to `origin` (`git push --atomic` when on a branch).
- `release:publish:oci` verifies clean tagged checkout matching `origin`, refuses if GHCR
  `:vX.Y.Z` already exists, runs `verify:run` (`tested_digest`), pushes the reproducible OCI
  artifact, and verifies remote digest == `tested_digest` and `cur8s.io/*` annotations via `oras`.
- `release:sign:oci` (optional, not required by `release:publish:gh`) enforces GitHub Actions OIDC
  (`GITHUB_ACTIONS=true`, `ACTIONS_ID_TOKEN_REQUEST_URL`, `GITHUB_WORKFLOW_REF`), verifies clean
  tagged checkout matching `origin` and GHCR `:vX.Y.Z` matching `vX.Y.Z@sha1:<HEAD>`, refuses if
  already signed by this workflow identity (`cosign verify` pre-check), signs the immutable GHCR
  digest with `cosign sign --yes`, and verifies with `cosign verify` against the workflow OIDC
  identity and GitHub OIDC issuer.
- `release:publish:gh` verifies clean tagged checkout matching `origin`, verifies GHCR `:vX.Y.Z`
  already exists for `vX.Y.Z@sha1:<HEAD>` with matching `cur8s.io/*` annotations (via `oras`),
  refuses if GitHub Release `vX.Y.Z` already exists, creates the release with `install.yaml` and
  verified OCI digest + `install.yaml` SHA-256 in notes, and verifies downloaded `install.yaml`
  matches `artifacts/rendered/deploy/flux.yaml` byte-for-byte.
- Preflight and verification checks are tested cleanly without unintended remote writes, and
  `bash -n`, `shellcheck`, and `mise run verify:run` pass.

### Update durable documentation and close out

Bring standards, architecture, user guide, local-development / release documentation, and parked
CI notes in sync with the implemented release workflow and tag conventions.

Done when:

- [Mise standard](../../../docs/standards/mise-standard.md) (`MISE-005`) and
  [Bash script standard](../../../docs/standards/bash-script-standard.md) (`BASH-005`) support
  nested task namespaces and lint all scripts under `.mise/`.
- [User guide](../../../docs/user-guide.md) reflects `vX.Y.Z` tags for both GitHub Releases and
  OCI `OCIRepository` and removes obsolete `cur8s.yaml` references.
- [01-source-to-artifact.md](../../../docs/architecture/01-source-to-artifact.md),
  [02-artifact-contents-and-metadata.md](../../../docs/architecture/02-artifact-contents-and-metadata.md),
  and [03-publication-and-self-management.md](../../../docs/architecture/03-publication-and-self-management.md)
  document the implemented packaging, metadata, tagging, publication, recovery, signing, and
  verification behavior accurately.
- [00-local-development.md](../../../docs/how-to/00-local-development.md) (and any release how-to
  if added) documents the release-cut and publication workflow, and
  [finalize-ci-workflows](../../parked/finalize-ci-workflows/overview.md) notes the updated
  `release:publish:{oci,gh}` / `release:sign:oci` tasks.
- All links, whitespace checks (`git diff --check`), shell lint, and `mise run verify:run` pass.
