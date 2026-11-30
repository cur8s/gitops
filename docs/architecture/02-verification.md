# Verification

Reviewing rendered YAML in Git is not enough on its own: static review cannot prove that another
machine reproduces the exact same bytes, or that CRDs, controller startup, self-management,
in-place upgrades, and recovery actually work against a real Kubernetes API server.

Before a release is cut, verification proves both reproducibility and live cluster behavior on
disposable k3d clusters:

- **No build drift (`verify:run`):** Re-runs `upstream:fetch` and `build:render` and fails on any
  uncommitted diff under `upstream/` or `rendered/`, proving the committed YAML reproduces
  byte-for-byte.
- **Bootstrap and self-management (`verify:run`):** Boots a pinned `rancher/k3s` cluster matching
  `KUBERNETES_VERSION`, runs Flux's preflight check, bootstraps `rendered/deploy/flux.yaml`, and
  confirms Flux reconciles itself from the local registry at the exact pushed OCI digest (using the
  repo-local [`test/sync.yaml`](../../test/sync.yaml) fixture).
- **Upgrade and recovery (`verify:upgrade`):** Bootstraps the previous release tag, upgrades in
  place via OCI to the current render without accidental pruning, and reapplies
  `rendered/deploy/flux.yaml` with server-side apply to confirm recovery.

Applying the rendered YAML to a live pinned API server is this package's Kubernetes compatibility
check; there is no separate static schema validator. Upstream Flux owns the supported Kubernetes
version range, while `KUBERNETES_VERSION` pins one explicit target—the latest reviewed patch of the
Kubernetes GA N-1 minor—within that range. Package verification does not cover Flux downgrades
(unsupported), multi-hop upgrade matrices, or consumer-specific cluster integrations.

For verification commands and how to advance the pinned Kubernetes runtime, see
[Local development](../how-to/00-local-development.md). Continue to
[Release artifacts](03-release-artifacts.md) for what each release ships and how it is identified.
