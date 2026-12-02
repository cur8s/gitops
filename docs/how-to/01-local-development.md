# Local development

Use this guide to set up the pinned toolchain, render manifests, test changes on local k3d
clusters, update pinned versions, and publish releases.

## Set up the repository

Install the [software prerequisites](../../README.md#prerequisites) (`mise` and Docker) and start
Docker. Standard utilities used by the scripts (`git`, `bash`, `curl`, `openssl`, `jq`, and `gh`
for GitHub Releases) come from the host. From the repository root:

```sh
mise trust
mise install
docker info >/dev/null
mise tasks
```

Expected result: `mise` installs the locked toolchain from [`mise.toml`](../../mise.toml) and
[`mise.lock`](../../mise.lock), Docker responds, and `mise tasks` lists the available tasks.

This repository manages two isolated k3d clusters—`dev` (`gitops-dev`) for interactive work and
`verify` (`gitops-verify`) for clean-room tests—using a repo-local, git-ignored `.kube/config`.
Run commands through `mise run` (or `mise exec -- kubectl ...` / `mise exec -- flux ...`) so the
pinned tools and kubeconfig are loaded.

## Render manifests

Edit authored configuration under [`src/`](../../src/README.md), then regenerate `rendered/`
([Fetch and render](../architecture/01-fetch-and-render.md)):

```sh
mise run build:render
git diff -- upstream src rendered mise.toml mise.lock
```

Expected result: `rendered/deploy/flux.yaml` is regenerated cleanly from `upstream/flux.yaml` and
`src/`. Inspect its diff alongside your source changes, and never hand-edit files under
`rendered/`. If `upstream/flux.yaml` is missing, run `mise run upstream:fetch` first.

## Iterate on the local `dev` cluster

Create the `dev` cluster (renders `rendered/`, boots Flux, pushes to the cluster's local registry,
and wires up self-management with [`test/sync.yaml`](../../test/sync.yaml)):

```sh
mise run dev:create
mise run dev:status
```

Expected result: Flux CRDs are `Established`, all three controllers are `Available`, and
`OCIRepository/gitops` and `Kustomization/gitops` report `Ready`.

After editing `src/`, re-render, push to the running `dev` cluster, and reconcile immediately:

```sh
mise run dev:update
```

Other useful `dev` tasks: `mise run dev:reconcile` (reconcile without re-rendering or pushing),
`mise run dev:watch` (continuous status view; Ctrl-C to stop), and `mise run dev:delete` (tear down
the cluster and its registry). For direct inspection:

```sh
mise exec -- kubectl --context k3d-gitops-dev -n flux-system get deployments
```

## Verify changes

Check whitespace.

```sh
git diff --check
git diff --cached --check
```

When `.mise/tasks/` or `scripts/` changes, run the
[Bash syntax and ShellCheck checks](../standards/bash-script-standard.md#bash-005-verify-scripts-with-bash--n-and-pinned-shellcheck).

Run the live fresh-install and self-management test (can be run before or after committing; never
modifies `upstream/` or `rendered/`):

```sh
mise run verify:install
```

Expected result: the task boots the pinned `verify` cluster, confirms Flux installs and reconciles
the exact pushed OCI digest, and deletes the cluster automatically. On failure, the cluster stays
up for debugging—inspect it and remove it before retrying:

```sh
mise exec -- flux --context k3d-gitops-verify get all -A
mise run verify:clean
```

Run the in-place OCI self-upgrade and server-side apply recovery test. See
[Verification](../architecture/02-verification.md) for what it checks.

```sh
mise run verify:upgrade
```

The task installs the release commit pinned by `UPGRADE_BASELINE_REF` in
[`mise.toml`](../../mise.toml) and upgrades to the checkout's rendered manifests. Set
`VERIFY_BASELINE_REF=<git-ref>` to test from another tag or commit with rendered manifests.
The `Verify upgrade` workflow provides the same override through its `baseline_ref` input.

## Update upstream Flux or tool pins

Check whether a newer Flux release is available:

```sh
mise run upstream:check
```

After updating `UPSTREAM_VERSION`, `KUBERNETES_VERSION`, or any standalone tool pin in
[`mise.toml`](../../mise.toml) (`flux2` and `kubectl` track `UPSTREAM_VERSION` and
`KUBERNETES_VERSION` automatically), refresh `mise.lock` for all four supported platforms and
install the updated tools:

```sh
mise lock --platform linux-x64,linux-arm64,macos-x64,macos-arm64
mise install
```

If `UPSTREAM_VERSION` changed, refresh `upstream/flux.yaml` explicitly:

```sh
mise run upstream:fetch
```

Then run `mise run build:render`, inspect the diffs (including `mise.lock`), and run
`mise run verify:install` and `mise run verify:upgrade`.

### Advance the Kubernetes test runtime

1. Confirm the current Kubernetes GA N-1 minor is within the pinned Flux release's supported range.
2. Check the newest stable k3s patch and suffix (such as `k3s1`) for that minor (for example via
   `curl -fsSL https://update.k3s.io/v1-release/channels`).
3. Confirm the `rancher/k3s:v<version>-<suffix>` image index publishes both `linux/amd64` and
   `linux/arm64`:

   ```sh
   docker manifest inspect rancher/k3s:v<version>-k3s1
   ```

4. Update `KUBERNETES_VERSION` in [`mise.toml`](../../mise.toml) (and the `K3S_IMAGE` suffix if
   needed), then refresh `mise.lock` and install `kubectl`:

   ```sh
   mise lock --platform linux-x64,linux-arm64,macos-x64,macos-arm64
   mise install
   ```

5. Run the verification gates:

   ```sh
   git diff --check
   mise run verify:install
   ```

## Rehearse a release in GitHub Actions

Dispatch the `Release` workflow from `main` or a candidate branch with `dry_run` enabled.
The x86_64 and ARM64 jobs validate the candidate version and pinned upgrade baseline, read
the published baseline from GitHub and GHCR, then run fresh-install and upgrade verification.
The branch rehearsal can use the current published version as its baseline when the candidate
and release tag point to different commits.

```sh
gh workflow run release.yml --ref main -f dry_run=true
```

## Cut and publish a release

See [Publishing releases](../architecture/04-publishing-releases.md) for the stage invariants and
recovery rules. You can pre-check credentials for any remote channel at any time with
`mise run auth:check:git`, `mise run auth:check:oci`, or `mise run auth:check:gh`.

1. Commit all working changes and bump `COMPONENT_VERSION` in [`mise.toml`](../../mise.toml) (skip
   the edit when cutting an already-committed unreleased version).
2. Confirm `UPGRADE_BASELINE_REF` points to the previous published stable release and run the
   upgrade and recovery test. For an initial release, proceed to the fresh-install test in the
   next step.

   ```sh
   mise run verify:upgrade
   ```

3. Cut the local release (validates SemVer, runs `verify:install`, commits `mise.toml` if modified,
   and creates local tag `vX.Y.Z` without pushing):

   ```sh
   mise run release:cut
   ```

4. Push the release commit and tag to `origin`. Keep a clean checkout at the release tag through
   the remaining publication steps.

   ```sh
   mise run release:publish:git
   ```

5. Publish and verify the OCI artifact in `CUR8S_REGISTRY` (requires registry login with
   `write:packages`). The task tests and packages the files extracted from the release tag.

   ```sh
   mise run release:publish:oci
   ```

6. Create the GitHub Release with `install.yaml` and verify the downloaded asset (requires `gh`
   write access). The task reruns `verify:install` and checks the published OCI digest before
   creating the release.

   ```sh
   mise run release:publish:gh
   ```

Advance `UPGRADE_BASELINE_REF` on `main` to the commit behind the newly published tag for the next
development cycle. Update the release tag in the comment beside the pin.

To inspect release history across all three channels (or individually with `release:list:git`,
`release:list:oci`, and `release:list:gh`):

```sh
mise run release:status
```

### Recover an interrupted release

Use `mise run release:status` or the corresponding `release:list` task to check whether the
destination has the version. If the destination confirms the version is absent, fix the cause
and retry that publication task. If the version exists, use a clean checkout of the release tag
and verify the existing result before continuing.

- **Git tag.** Compare the local and origin tags with the checked-out commit. If the check
  succeeds, continue with OCI publication.

  ```sh
  mise exec -- scripts/release/git.sh require-origin-tag
  ```

- **OCI artifact.** Reproduce the tested OCI digest in the disposable verification cluster, then
  compare it with the registry digest and verify the annotations. Continue to GitHub publication
  only after this check passes.

  ```sh
  tested_digest="$(mise exec -- scripts/oci/oci.sh test-digest)" &&
    mise exec -- scripts/oci/oci.sh verify-published "$tested_digest"
  ```

- **GitHub Release.** Confirm that the release notes list the verified OCI digest. Download
  `install.yaml` and compare it with the tagged manifest using the existing verification helper.

  ```sh
  mise exec -- scripts/release/github.sh verify-asset
  ```

If verification confirms an incorrect published tag, digest, or release asset, leave the published
version in place. Fix the defect on `main` and cut a new patch release.
