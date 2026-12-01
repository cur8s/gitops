# Plan: Finalize the CI workflows

## Context

### Outcome

Pull requests and pushes to `main` run the shell, fresh-install, and upgrade gates on GitHub Actions.
A protected release tag on a checked `main` commit publishes a verified OCI digest with a keyless
signature and a GitHub Release with `install.yaml` and its Sigstore bundle. An interrupted
publication can resume from verified remote state.

### Approach

Start with one PR that proves the hosted runner and fresh-install gate together. Review its green
Actions run before starting upgrade coverage. Build on that runner setup for the release rehearsal,
then review the staging evidence before enabling production tag publication. The
[overview](overview.md) records workflow behavior, permissions, and publication invariants. The
[historical YAML](sources/.github/workflows/) provides reference material for the triggers and jobs.

Use the current release tasks and local verification commands as entry points. Make the workflow
responsible for event routing, job permissions, and ordering. Follow the repository's local setup
and verification guide for each change. A hosted run must pass on the revision under review.
Pushes, tag creation on the remote, and artifact publication require explicit authorization.
See [Local development](../../../docs/how-to/01-local-development.md#verify-changes).

## Milestones

### Hosted CI and fresh install

One read-only CI job runs the shell checks and `verify:install` on the pinned Linux runner.

**Done when**

- A PR run installs the locked tools on `ubuntu-24.04`, passes script lint, and boots the pinned
  k3d runtime. Flux reconciles the exact OCI digest and the verification cluster is removed.
- The same check reports on `main` and on docs-only and `work/`-only PRs.

#### Phase 1 — Restore the first CI check

- [ ] Add `.github/workflows/ci.yml` with `pull_request` and `push` to `main`, per-ref
  cancellation, `contents: read`, and a stable job name suitable for branch protection.
- [ ] Use SHA-pinned checkout and `jdx/mise-action` with an explicit mise version and locked
  installs. Check `docker info` and `mise tasks` on the runner before cluster verification.
- [ ] Run `bash -n` per script and the pinned ShellCheck via mise, then run
  `mise run verify:install`. Use the commands in the
  [Bash script standard](../../../docs/standards/bash-script-standard.md#bash-005-verify-scripts-with-bash--n-and-pinned-shellcheck).
- [ ] Check the workflow diff and observe a passing PR run for the reviewed revision. Review that
  result before requiring the check. After merge, confirm the `main` trigger and check reporting
  on docs-only and `work/`-only changes.

### Hosted upgrade and recovery gate

CI runs `verify:upgrade` using the published baseline policy in the overview.

**Done when**

- A hosted run exercises upgrade and recovery from `v0.1.0` while the checkout still declares
  `COMPONENT_TAG=v0.1.0`. It selects the published tag at a different commit and logs the choice.
- The job reports an explicit skip when no eligible published release exists. A failed query,
  invalid baseline, or failed upgrade makes the check fail.

### Read-only release rehearsal

Manual dispatch exercises the release checkout, preflight, and cluster gates on the same runner.

**Done when**

- The workflow is registered on the default branch and a branch dry run passes locked setup,
  GitHub and GHCR read access, `verify:install`, and `verify:upgrade` when a baseline exists.
- The release ref checks reject a branch for a real release and reject a tag that differs from
  `COMPONENT_TAG`. The upgrade gate selects a published stable baseline strictly below a release
  tag. The rehearsal operates with read-only credentials.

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
  consumer verification. Dependabot covers GitHub Actions pins.
