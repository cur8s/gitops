---
title: "Add upgrade and recovery verification"
summary: "Extend end-to-end verification beyond fresh bootstrap to test in-place OCI self-upgrades and bootstrap recovery of Flux on the disposable verify cluster."
---

# Add upgrade and recovery verification

Today `verify:run` bootstraps `artifacts/rendered/deploy/flux.yaml` and points `OCIRepository/gitops` at the exact same bytes, so nothing mutates during self-management. That misses in-place upgrade failure modes: `kustomize-controller` restarting itself under `wait: true` and `prune: true`, immutable-field rejections on existing objects, in-place CRD schema updates, accidental pruning, and Server-Side Apply field-manager conflicts during bootstrap recovery. (The preserved Flux bootstrap proposal at `git show ce5a6c7:work/todo/2-move-self-management-to-consumer/flux-bootstrap-proposal.md` also calls for covering phase 1, readiness, phase 2, first reconciliation, and a subsequent version update.)

## Agreed design (2026-11-27)

- **Package scope:** Test Flux upgrading itself inside `flux-system` only (not dependent Cur8s packages or multi-component cluster integration).
- **Cluster reuse:** Reuse the existing `verify` cluster (`gitops-verify`); do not introduce a third cluster type. Delete on pass and preserve on failure, matching `verify:run`.
- **Single-version working tree + Git baseline:** Keep `artifacts/rendered/` holding only the current version (no versioned subdirectories in the checkout). Extract the baseline `artifacts/rendered/` from an earlier Git release tag (or commit such as `fd1f1ba` for Flux `v2.9.0` before tags exist) into a temp directory with `git archive <baseline-ref> artifacts/rendered | tar -x -C "$tmpdir"` — no `git checkout` and no older `flux` CLI binary or `mise.lock` pin needed.
- **Local role tags:** Push two disposable test-role tags (`:from` for baseline, `:to` for current `artifacts/rendered/`) to the k3d cluster's local OCI registry. Controller container images continue pulling from public `ghcr.io/fluxcd/*`, and `OCIRepository/gitops` + `test/sync.yaml` are applied directly without a separate sync OCI artifact.

### Seven-step verification sequence

1. **Create cluster:** `.mise/cluster/cluster.sh create verify` (empty pinned Kubernetes cluster + local OCI registry).
2. **Extract baseline:** `git archive <baseline-ref> artifacts/rendered | tar -x -C "$tmpdir"` (leaves working tree untouched).
3. **Bootstrap old version:** Server-side apply `$tmpdir/artifacts/rendered/deploy/flux.yaml`; wait for Flux CRDs `Established` and controller Deployments `Available`.
4. **Establish self-management on `:from`:** Push `$tmpdir/artifacts/rendered/` to the local registry as `gitops:from`, create `OCIRepository/gitops` (`tag: from`), apply `test/sync.yaml` (`Kustomization/gitops` with `prune: true`, `wait: true`), and wait for both to report `Ready`. This transfers SSA field ownership to `kustomize-controller` and populates `.status.inventory` to match a steady-state production cluster.
5. **Push candidate as `:to`:** Push current `artifacts/rendered/` to the local registry as `gitops:to` via `.mise/cluster/push-artifact.sh` (cluster stays on `:from`).
6. **Upgrade in place & assert convergence:** Patch `OCIRepository/gitops` from `tag: from` to `tag: to` (do not run `kubectl apply` on `flux.yaml`) and run `flux -n flux-system reconcile kustomization gitops --with-source`. Assert `OCIRepository/gitops` and `Kustomization/gitops` reach `Ready=True` with `lastAppliedRevision` starting with `to@sha256:`, and all 3 controller Deployments are `Available` at the target `app.kubernetes.io/version` (`$UPSTREAM_TAG`).
7. **Recovery check & cleanup:** Reapply current `artifacts/rendered/deploy/flux.yaml` via `kubectl apply --server-side`, wait for CRDs `Established` and Deployments `Available`, run `flux -n flux-system reconcile kustomization gitops`, verify `Kustomization/gitops` remains `Ready` without SSA conflicts, and delete `verify` on pass.

## Proposed boundaries and open decisions

- **Rollback policy (proposed):** Document in [User guide](../../../docs/user-guide.md) that recovery means rolling **forward** to a corrected immutable version (or re-bootstrapping with `install.yaml` if Flux cannot reconcile itself); downgrading across Flux versions is unsupported because Kubernetes does not safely downgrade CRD schemas/storage versions.
- **Explicitly out of scope (proposed):** Historical Flux version matrices (`2.7 → 2.8 → 2.9 → 2.10`), older toolchain pins in `mise.toml`/`mise.lock`, and synthetic broken-YAML failure-injection harnesses.
- **Open — baseline timing:** Implement now using a Git commit baseline (e.g. `fd1f1ba`) until `0.1.0` is tagged, or complete [Harden OCI packaging and release publication](../7-harden-release-publication/overview.md) first so the baseline can default to the latest Git release tag.
- **Open — task placement:** Run the upgrade + recovery flow inside `verify:run`, or as a separate task (such as `verify:upgrade`) invoked locally / in CI alongside `verify:run`.
- **Implementation note:** `.mise/cluster/push-artifact.sh` currently hardcodes `artifact_dir="artifacts/rendered"`; pushing the extracted baseline `:from` will either pass a path argument or invoke `flux push artifact` directly against `$tmpdir/artifacts/rendered`.
