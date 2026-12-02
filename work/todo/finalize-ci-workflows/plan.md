# Plan: Finalize the CI workflows

## Context

### Outcome

Pushes to `main` that match the [fresh-install trigger](overview.md#fresh-install-trigger) run
fresh-install verification on x86_64 and ARM64 GitHub-hosted runners.
Manual dispatch runs upgrade and recovery verification on both architectures from the pinned
baseline commit.
A protected release tag on a checked `main` commit publishes a verified OCI digest with a keyless
signature and a GitHub Release with `install.yaml` and its Sigstore bundle. An interrupted
publication can resume from verified remote state.

### Approach

Build on the hosted fresh-install runner setup for upgrade coverage and the release rehearsal,
then review the staging evidence before enabling production tag publication. The
[overview](overview.md) records workflow behavior, permissions, and publication invariants. The
[historical YAML](sources/.github/workflows/) provides reference material for the triggers and jobs.

Use the current release tasks and local verification commands as entry points. Make the workflow
responsible for event routing, job permissions, and ordering. Follow the repository's local setup
and verification guide for each change. A hosted run must pass on the revision under review.
Pushes, tag creation on the remote, and artifact publication require explicit authorization.
See [Local development](../../../docs/how-to/01-local-development.md#verify-changes).

## Milestones

### Hosted upgrade and recovery gate

Run the [upgrade workflow](overview.md#verify-upgradeyml-manual-upgrade-and-recovery) on demand
to prove the pinned baseline and cluster test on both architectures.

**Done when**

- A manual hosted run exercises upgrade and recovery on x86_64 and ARM64 from the same published
  `v0.1.0` baseline while the checkout still declares `COMPONENT_TAG=v0.1.0`.
- A dispatch can supply an explicit baseline override. An invalid baseline fails before k3d creates
  a cluster.

#### Phase 1 — Add manual upgrade verification

- [x] Add the read-only `Verify upgrade` workflow with two architecture runners and a baseline
  pin in `mise.toml`. Register its action dependencies in the workflow lockfile.
- [ ] Dispatch the workflow after it lands on the default branch. Check the selected baseline,
  upgrade and recovery result, and cluster cleanup on both runners.

### Read-only release rehearsal

Manual dispatch exercises the release checkout, preflight, and cluster gates on the same runner.

**Done when**

- The workflow is registered on the default branch and a branch dry run passes locked setup,
  GitHub and GHCR read access, `verify:install`, and `verify:upgrade` when a baseline exists.
- The release ref checks reject a branch for a real release and reject a tag that differs from
  `COMPONENT_TAG`. The release preflight confirms the pin matches the previous published stable
  release. The rehearsal operates with read-only credentials.
- Release publication waits for upgrade verification on both architectures against the tagged
  commit. The OCI publication job depends on this gate, and the GitHub Release job depends on
  the signed OCI artifact.

### Staging publication, signing, and recovery

A controlled tag runs the release job chain against staging destinations. Use the corresponding
workflow tag identity in staging so the consumer check exercises the same identity rules.

**Done when**

- The pinned Cosign tool is locked for all supported platforms. The staging `GITHUB_TOKEN` can
  publish to the associated GHCR package and pass the GitHub release auth preflight.
- The OCI signature covers the exact tested digest. The pinned Flux source-controller reports
  `SourceVerified=True` with a policy matching the GitHub Actions issuer and staging tag identity.
- The draft contains the exact tagged `install.yaml` and a verified `install.yaml.sigstore.json`
  before publication. The downloaded pair verifies against the same identity.
- Reruns after an OCI push, after signing, or during GitHub Release publication resume from verified
  state. A mismatch fails the run and preserves the published version.

### Production tag publication

Protected tags trigger the same verified release workflow for the canonical repository and package.

**Done when**

- The release version bump goes through a PR. The tag targets a `main` commit with passing CI,
  and the tag rules restrict creation, updates, and deletion. The workflow validates the tag and
  commit before any writes.
- An authorized release publishes the expected signed digest and both GitHub Release assets.
  The OCI signature and downloaded bundle verify against the production issuer and tag identity.
- The release guide explains the new handoff from pushing the Git tag to Actions, recovery, and
  consumer verification.
