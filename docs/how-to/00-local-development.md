# Local development

> [!NOTE]
> Use this guide to set up the pinned toolchain, regenerate the deployment payload, try a change
> on a disposable cluster, and verify the committed result.

## Set up the repository

Install the [software prerequisites](../../README.md#prerequisites) and start the Docker daemon.
The task scripts also use Git, Bash, curl, OpenSSL, jq, `gh` (for GitHub Release publication), and
standard shell utilities from the host. Run the following from the repository root:

```sh
mise trust
mise install
docker info >/dev/null
mise tasks
```

Expected result: mise installs the locked toolchain, Docker responds, and mise lists the repository
tasks. [`mise.toml`](../../mise.toml) owns tool selections and environment values;
[`mise.lock`](../../mise.lock) records the tool downloads and checksums.

The repository has two local k3d clusters: `dev` (`gitops-dev`) and `verify` (`gitops-verify`). All
`dev:*` tasks target `dev`; `verify:*` tasks own `verify`. Their contexts live in the repository's
ignored `.kube/config`. Use `mise run` for tasks, or `mise exec -- kubectl ...` and
`mise exec -- flux ...` for direct inspection, so the repository's environment is loaded.

## Regenerate the deployment payload

Edit authored installation configuration under [`src/`](../../src/README.md). The captured
upstream manifest lives in [`upstream/flux.yaml`](../../upstream/flux.yaml); refresh it explicitly
when changing the selected upstream release, as described below.

```sh
mise run build:render
git diff -- upstream src rendered mise.toml mise.lock
```

Expected result: `rendered/` is regenerated from the captured input and authored
configuration. Inspect its diff alongside the producing changes. Keep authored changes in their
source files and regenerate their output; do not hand-edit the rendered files.

`build:render` first removes the whole `rendered/` tree, then regenerates the rendered payload.
Captured upstream input and authored configuration survive cleanup. Keep all hand-authored files
outside `rendered/`. If the captured manifest is missing, run `mise run upstream:fetch`, then
render again. Rendering itself does not fetch upstream or require a cluster.

[From source to artifact](../architecture/01-source-to-artifact.md) explains the input boundary
and committed review surface. [Artifact contents and metadata](../architecture/02-artifact-contents-and-metadata.md)
identifies the generated files.

## Try an uncommitted candidate locally

Create the development environment (which runs `build:render` first, then boots Flux, pushes to
the local registry, and wires up self-management):

```sh
mise run dev:create
mise run dev:status
```

Expected result: `rendered/` is regenerated, Flux's CRDs become `Established` and its
controllers become `Available`, the payload is pushed to the new cluster's local registry, the
repo-local [`test/sync.yaml`](../../test/sync.yaml) fixture is applied, and `OCIRepository/gitops`
and `Kustomization/gitops` report Ready.

After further edits under `src/`, push the regenerated payload to the running `dev` cluster
and reconcile immediately:

```sh
mise run dev:update
```

To trigger reconciliation without re-rendering or pushing, run `mise run dev:reconcile` (which
targets only this component's Kustomization and its source). For continuous observation, run
`mise run dev:watch` and stop it with Ctrl-C. For direct controller inspection, use the cluster's
context through mise:

```sh
mise exec -- kubectl --context k3d-gitops-dev -n flux-system get deployments
```

When finished, remove the environment and its local registry:

```sh
mise run dev:delete
```

This workflow tests a candidate before committing. The committed-tree check below establishes
the additional guarantee that fresh capture and rendering match the recorded files.

## Verify the committed result

Check whitespace in both unstaged and staged changes (and lint bash scripts when `.mise/tasks/` or
`scripts/` changed):

```sh
git diff --check
git diff --cached --check
find .mise/tasks scripts -type f \( -path '.mise/tasks/*' -o -name '*.sh' \) -exec bash -n {} +
find .mise/tasks scripts -type f \( -path '.mise/tasks/*' -o -name '*.sh' \) -exec mise exec -- shellcheck {} +
```

Commit changed captured inputs or authored configuration together with their regenerated output
when authorized under the [agent instructions](../../AGENTS.md). Once `upstream/` and
`rendered/` match the committed tree, run the combined verification task:

```sh
mise run verify:run
```

The task captures upstream, renders, and checks those two directories for Git changes before
creating a cluster. Staged changes count too: it stops before the cluster test if the captured
input or rendered output is uncommitted, even when that output was regenerated correctly. Use the
candidate workflow above while preparing that change for review.

After the committed-tree check, the task creates the verify cluster from the pinned `K3S_IMAGE`
derived from `KUBERNETES_VERSION`, asserts that both `kubectl` and the Kubernetes API server match
that version, runs `flux check --pre`, boots Flux, pushes to its local registry, and verifies
self-management. Expected result: the task exits successfully
and removes its cluster and registry. It exercises fresh installation, self-management, and
reconciled OCI digest verification on the selected runtime; the
[verification scope](../architecture/03-publication-and-self-management.md#verification-scope)
describes its limits.

If the cluster stage fails, the environment is retained for inspection. Diagnose it with the
verify context, then remove it explicitly:

```sh
mise exec -- flux --context k3d-gitops-verify get all -A
mise run verify:clean
```

A failed drift check creates no verify cluster. A verify cluster kept from an earlier failure must
be removed with `verify:clean` before retrying.

To verify in-place OCI self-upgrade and Server-Side Apply bootstrap recovery from the previous Git
release tag to the current committed render, run:

```sh
mise run verify:upgrade
```

`verify:upgrade` runs the same drift check and reuses the disposable `verify` cluster (deleted on
pass, preserved on failure for `verify:clean`). It extracts the baseline `rendered/` payload
(falling back to `artifacts/rendered/` for older tags) from
the previous `vX.Y.Z` Git release tag with `git archive` (leaving the working tree untouched),
bootstraps and establishes self-management on local tag `:from`, pushes the current render as `:to`,
switches `OCIRepository/gitops` to `:to`, asserts all three controller Deployments converge at
`UPSTREAM_TAG`, and reapplies `rendered/deploy/flux.yaml` with server-side apply
(`--force-conflicts`) and reconciles again to confirm recovery and field-ownership handback. Set
`VERIFY_BASELINE_REF=<git-ref>` to test against an explicit tag or commit.

## Update an upstream version or tool pin

After changing `UPSTREAM_VERSION`, `KUBERNETES_VERSION`, or any standalone tool pin in
[`mise.toml`](../../mise.toml) (`flux2` and `kubectl` derive their versions automatically from
`UPSTREAM_VERSION` and `KUBERNETES_VERSION`), refresh all supported lockfile platforms and install
the selected toolchain:

```sh
mise lock --platform linux-x64,linux-arm64,macos-x64,macos-arm64
mise install
```

If the Flux release changed, capture its installation explicitly:

```sh
mise run upstream:fetch
```

Render, inspect the source and output diffs, and use the candidate and committed-result workflows
above. Review the lockfile with the pin change. A green run on the selected runtime is required
before treating a changed installation as verified.

### Advance the Kubernetes test runtime

The local `dev` and `verify` clusters pin `KUBERNETES_VERSION` to the newest reviewed GA patch of
the current Kubernetes **GA N-1** minor (rolling latest-patch tag rather than a fixed container
digest). Advancing the runtime is always a reviewed repository change:

1. Confirm the current Kubernetes GA N-1 minor and verify it lies within the pinned Flux release's
   documented Kubernetes support range.
2. Check the newest stable k3s patch release and packaging suffix (such as `k3s1`) for that minor
   (for example via `curl -fsSL https://update.k3s.io/v1-release/channels`).
3. Confirm the `rancher/k3s:v<version>-<suffix>` OCI image index publishes both `linux/amd64` and
   `linux/arm64` manifests:

   ```sh
   docker manifest inspect rancher/k3s:v<version>-k3s1
   ```

4. Update `KUBERNETES_VERSION` in [`mise.toml`](../../mise.toml) (and update the `K3S_IMAGE`
   packaging suffix if upstream uses a suffix other than `k3s1`). `[tools].kubectl` tracks
   `KUBERNETES_VERSION` automatically.
5. Refresh `mise.lock` for all four supported platforms and install the updated `kubectl`:

   ```sh
   mise lock --platform linux-x64,linux-arm64,macos-x64,macos-arm64
   mise install
   ```

6. If the tested Kubernetes minor changed, update
   [Install and operate](01-install-and-operate.md#kubernetes-compatibility).
7. Run the drift, whitespace, and end-to-end verification gates:

   ```sh
   git diff --check
   mise run verify:run
   ```

The development and verify tasks push to local registries. Remote publication is a separate,
explicitly authorized sequence described in
[Publication and self-management](../architecture/03-publication-and-self-management.md):

## Cut and publish a release

1. Commit all working changes and bump `COMPONENT_VERSION` in [`mise.toml`](../../mise.toml) (skip
   the edit if cutting an already-committed unreleased version such as `0.1.0`).
2. Cut the local release (validates SemVer and tag absence, runs `verify:run`, commits `mise.toml`
   when modified, and creates the local annotated `vX.Y.Z` tag without pushing):

   ```sh
   mise run release:cut
   ```

3. Push the release commit and tag atomically to `origin` (you can pre-check Git push auth anytime
   with `mise run auth:check:git`):

   ```sh
   mise run release:publish:git
   ```

4. Publish and verify the reproducible OCI artifact in `CUR8S_REGISTRY` (requires registry login
   with `write:packages` scope; you can pre-check credentials anytime with
   `mise run auth:check:oci`):

   ```sh
   mise run release:publish:oci
   ```

5. Create the GitHub Release with `install.yaml` and verify the downloaded asset (requires `gh`
   authenticated with write access; you can pre-check anytime with `mise run auth:check:gh`):

   ```sh
   mise run release:publish:gh
   ```

If any remote step fails before writing, fix the cause and re-run that single task; never retag or
overwrite an already-published version.

To inspect release history across all three channels without opening GitHub, run:

```sh
mise run release:status
```

You can also inspect an individual channel with `mise run release:list:git`,
`mise run release:list:oci`, or `mise run release:list:gh`.
