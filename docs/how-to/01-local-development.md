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

Check whitespace (and lint Bash scripts whenever `.mise/tasks/` or `scripts/` changed):

```sh
git diff --check
git diff --cached --check
find .mise/tasks scripts -type f \( -path '.mise/tasks/*' -o -name '*.sh' \) -exec bash -n {} +
find .mise/tasks scripts -type f \( -path '.mise/tasks/*' -o -name '*.sh' \) -exec mise exec -- shellcheck {} +
```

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

To test in-place OCI self-upgrade from the previous release tag and server-side apply recovery
([Verification](../architecture/02-verification.md)):

```sh
mise run verify:upgrade
```

Set `VERIFY_BASELINE_REF=<git-ref>` to test upgrading from a specific tag or commit.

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

5. If the tested Kubernetes minor changed, update
   [Install and operate](00-install-and-operate.md#kubernetes-compatibility).
6. Run the verification gates:

   ```sh
   git diff --check
   mise run verify:install
   ```

## Cut and publish a release

See [Publishing releases](../architecture/04-publishing-releases.md) for the stage invariants and
recovery rules. You can pre-check credentials for any remote channel at any time with
`mise run auth:check:git`, `mise run auth:check:oci`, or `mise run auth:check:gh`.

1. Commit all working changes and bump `COMPONENT_VERSION` in [`mise.toml`](../../mise.toml) (skip
   the edit when cutting an already-committed unreleased version).
2. Cut the local release (validates SemVer, runs `verify:install`, commits `mise.toml` if modified,
   and creates local tag `vX.Y.Z` without pushing):

   ```sh
   mise run release:cut
   ```

3. Push the release commit and tag to `origin`:

   ```sh
   mise run release:publish:git
   ```

4. Publish and verify the OCI artifact in `CUR8S_REGISTRY` (requires registry login with
   `write:packages`):

   ```sh
   mise run release:publish:oci
   ```

5. Create the GitHub Release with `install.yaml` and verify the downloaded asset (requires `gh`
   write access):

   ```sh
   mise run release:publish:gh
   ```

If a remote step fails before writing, fix the cause and re-run just that task; never retag or
overwrite a published version.

To inspect release history across all three channels (or individually with `release:list:git`,
`release:list:oci`, and `release:list:gh`):

```sh
mise run release:status
```
