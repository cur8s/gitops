#!/usr/bin/env bash
# Own the in-place OCI self-upgrade and Server-Side Apply bootstrap recovery
# verification against an existing verify cluster.
#
# Fresh-bootstrap verification (install-component.sh) applies flux.yaml and
# immediately reconciles the exact same bytes, so nothing mutates during
# self-management. That misses upgrade-only failure modes: kustomize-controller
# restarting itself under wait: true and prune: true, CRD schema updates,
# immutable-field rejections, accidental pruning, and Server-Side Apply
# field-manager conflicts when an operator later re-runs bootstrap recovery.
#
# Extracting the baseline rendered payload from Git history via git archive and
# pushing two local test-role tags (:from and :to) to the cluster's disposable
# registry exercises a full steady-state upgrade and recovery cycle without
# modifying the working tree or requiring older toolchain pins.
#
# Run by verify:upgrade after scripts/cluster/cluster.sh create verify; not a mise task.
#
#   scripts/cluster/verify-upgrade.sh
#   VERIFY_BASELINE_REF=<git-ref> scripts/cluster/verify-upgrade.sh
set -euo pipefail
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${KUBECONFIG:?must be set (mise.toml [env]); run through mise}"
: "${FLUX_BOOTSTRAP_MANIFEST:?must be set (mise.toml [env]); run through mise}"
: "${FLUX_SYNC_PATH:?must be set (mise.toml [env]); run through mise}"

if [[ $# -ne 0 ]]; then
  echo "usage: $0" >&2
  exit 1
fi

# Track the extracted baseline temp directory so EXIT cleanup always removes it
# even when a cluster assertion fails and the verify cluster is preserved.
baseline_dir=""
cleanup() {
  if [[ -n "$baseline_dir" ]]; then
    rm -rf "$baseline_dir"
  fi
}
trap cleanup EXIT

kube_context="$(scripts/cluster/cluster.sh context verify)"

# Select the baseline Git ref to upgrade from. An explicit VERIFY_BASELINE_REF
# override wins (useful for testing against an older commit or tag). Otherwise,
# pick the newest SemVer vX.Y.Z tag excluding COMPONENT_TAG so verifying a newly
# cut release still upgrades from the previous release rather than itself; fall
# back to COMPONENT_TAG when it is the only release tag. Sorting in jq avoids
# relying on GNU-only `sort -V` across macOS and Linux.
resolve_baseline_ref() {
  if [[ -n "${VERIFY_BASELINE_REF:-}" ]]; then
    echo "$VERIFY_BASELINE_REF"
    return 0
  fi

  local tags_raw
  local selected
  tags_raw="$(git tag -l 'v*')"
  selected="$(jq -rn --arg raw "$tags_raw" --arg current "$COMPONENT_TAG" '
    def is_semver: test("^v(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$");
    def sort_key($t):
      ($t | sub("^v"; "") | split(".") | map(tonumber)) as $v
      | [-$v[0], -$v[1], -$v[2], $t];
    ($raw | split("\n") | map(select(length > 0 and is_semver)) | sort_by(sort_key(.))) as $tags
    | (($tags | map(select(. != $current)) | first) // ($tags | first) // empty)
  ')"

  if [[ -z "$selected" ]]; then
    echo "❌ no baseline Git release tag found — create a vX.Y.Z tag or set VERIFY_BASELINE_REF" >&2
    exit 1
  fi

  if [[ "$selected" == "$COMPONENT_TAG" ]]; then
    echo "ℹ️  no release tag earlier than ${COMPONENT_TAG}; using ${selected} as baseline" >&2
  fi
  echo "$selected"
}

# Confirm that both the OCIRepository source and the self-management
# Kustomization converged on the exact <tag>@<digest> pushed to the local
# registry, rather than reporting Ready on a stale cached revision.
assert_revisions() {
  local expected_revision="$1"
  local reconciled_revision
  local applied_revision
  reconciled_revision="$(kubectl --context "$kube_context" -n flux-system \
    get ocirepository "$COMPONENT_NAME" -o jsonpath='{.status.artifact.revision}')"
  applied_revision="$(kubectl --context "$kube_context" -n flux-system \
    get kustomization "$COMPONENT_NAME" -o jsonpath='{.status.lastAppliedRevision}')"

  if [[ "$reconciled_revision" != "$expected_revision" ]]; then
    echo "❌ OCIRepository/${COMPONENT_NAME} reconciled ${reconciled_revision:-<empty>}, expected ${expected_revision}" >&2
    exit 1
  fi
  if [[ "$applied_revision" != "$expected_revision" ]]; then
    echo "❌ Kustomization/${COMPONENT_NAME} applied ${applied_revision:-<empty>}, expected ${expected_revision}" >&2
    exit 1
  fi
}

# Verify the exact set of three Flux controller Deployments remains present and
# healthy at UPSTREAM_TAG. Checking exact membership catches accidental pruning
# under `prune: true` (or stray controllers), while checking both the version
# label and availableReplicas proves the target rollout actually completed.
assert_controllers() {
  local actual_deployments
  local expected_deployments
  expected_deployments="$(printf '%s\n' kustomize-controller notification-controller source-controller)"
  actual_deployments="$(kubectl --context "$kube_context" -n flux-system \
    get deploy -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | sort)"

  if [[ "$actual_deployments" != "$expected_deployments" ]]; then
    echo "❌ unexpected Deployments in flux-system:" >&2
    echo "$actual_deployments" >&2
    echo "   expected:" >&2
    echo "$expected_deployments" >&2
    exit 1
  fi

  local deploy
  local version
  local desired
  local available
  for deploy in source-controller kustomize-controller notification-controller; do
    version="$(kubectl --context "$kube_context" -n flux-system \
      get deploy "$deploy" -o jsonpath='{.metadata.labels.app\.kubernetes\.io/version}')"
    if [[ "$version" != "$UPSTREAM_TAG" ]]; then
      echo "❌ Deployment/${deploy} has app.kubernetes.io/version=${version:-<empty>}, expected ${UPSTREAM_TAG}" >&2
      exit 1
    fi
    desired="$(kubectl --context "$kube_context" -n flux-system \
      get deploy "$deploy" -o jsonpath='{.spec.replicas}')"
    available="$(kubectl --context "$kube_context" -n flux-system \
      get deploy "$deploy" -o jsonpath='{.status.availableReplicas}')"
    if [[ -z "$available" || "$available" -lt 1 || "$available" != "${desired:-1}" ]]; then
      echo "❌ Deployment/${deploy} availableReplicas=${available:-0}, expected ${desired:-1}" >&2
      exit 1
    fi
  done
}

# Resolve and validate the baseline commit before touching the cluster, then
# materialize only its rendered payload directory into a temporary directory
# via git archive so the working tree stays untouched. Support both rendered/
# and the earlier artifacts/rendered/ path used by older release tags.
baseline_ref="$(resolve_baseline_ref)"
baseline_sha="$(git rev-parse --verify --quiet "${baseline_ref}^{commit}" || true)"
if [[ -z "$baseline_sha" ]]; then
  echo "❌ baseline ref '${baseline_ref}' does not resolve to a Git commit" >&2
  exit 1
fi
baseline_short_sha="$(git rev-parse --short "$baseline_sha")"

baseline_payload_dir=""
if git cat-file -e "${baseline_sha}:rendered/deploy/flux.yaml" 2>/dev/null; then
  baseline_payload_dir="rendered"
elif git cat-file -e "${baseline_sha}:artifacts/rendered/deploy/flux.yaml" 2>/dev/null; then
  baseline_payload_dir="artifacts/rendered"
else
  echo "❌ baseline ${baseline_ref} (${baseline_short_sha}) does not contain rendered/deploy/flux.yaml or artifacts/rendered/deploy/flux.yaml" >&2
  exit 1
fi

baseline_dir="$(mktemp -d)"
git archive "$baseline_sha" "$baseline_payload_dir" | tar -x -C "$baseline_dir"
baseline_manifest="${baseline_dir}/${baseline_payload_dir}/deploy/flux.yaml"

# Step 1: Bootstrap the baseline controllers on the empty verify cluster.
# Server-side apply handles the large Flux CRDs cleanly; wait for CRDs to be
# Established and Deployments Available before creating Flux custom resources.
echo "🔼 [1/5] Bootstrapping baseline ${baseline_ref} (${baseline_short_sha})..."
flux --context "$kube_context" check --pre
kubectl --context "$kube_context" apply --server-side -f "$baseline_manifest"
kubectl --context "$kube_context" wait crd -l app.kubernetes.io/part-of=flux \
  --for=condition=Established --timeout=2m
kubectl --context "$kube_context" -n flux-system \
  wait deploy --all --for=condition=Available --timeout=3m

# Step 2: Establish steady-state self-management on :from before upgrading.
# Reconciling the baseline via Kustomization transfers Server-Side Apply field
# ownership to kustomize-controller and populates .status.inventory so the
# subsequent upgrade starts from the same state as a production cluster.
# Host tools push via localhost:<port>; Flux pulls from <cluster>-registry:5000.
echo "📦 [2/5] Establishing self-management on :from (${baseline_ref})..."
registry_host_address="$(scripts/cluster/cluster.sh registry-host-address verify)"
registry_cluster_address="$(scripts/cluster/cluster.sh registry-cluster-address verify)"
oci_repository_url="oci://${registry_cluster_address}/${COMPONENT_NAME}"

baseline_revision="${baseline_ref}@sha1:${baseline_sha}"
from_digest="$(scripts/oci/oci.sh push "$registry_host_address" from "${baseline_dir}/${baseline_payload_dir}" "$baseline_revision")"

flux --context "$kube_context" create source oci "$COMPONENT_NAME" \
  --url "$oci_repository_url" \
  --tag from --insecure --interval 1m
kubectl --context "$kube_context" apply -f "$FLUX_SYNC_PATH"

kubectl --context "$kube_context" -n flux-system \
  wait ocirepository "$COMPONENT_NAME" --for=condition=Ready --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait kustomization "$COMPONENT_NAME" --for=condition=Ready --timeout=5m
assert_revisions "from@${from_digest}"

# Step 3: Push the candidate working-tree rendered/ as :to using the
# standard oci.sh push contract. The cluster remains on :from until step 4.
echo "📦 [3/5] Pushing candidate payload as :to (${COMPONENT_TAG}, ${UPSTREAM_TAG})..."
to_digest="$(scripts/oci/oci.sh push "$registry_host_address" to)"

# Step 4: Trigger an in-place self-upgrade by switching only OCIRepository's
# tag from :from to :to (never kubectl apply on flux.yaml), then reconcile and
# verify exact digest convergence and healthy controllers at UPSTREAM_TAG.
echo "🚀 [4/5] Upgrading in place from :from to :to via OCI reconciliation..."
kubectl --context "$kube_context" -n flux-system \
  patch ocirepository "$COMPONENT_NAME" --type=merge -p '{"spec":{"ref":{"tag":"to"}}}'
flux --context "$kube_context" -n flux-system \
  reconcile kustomization "$COMPONENT_NAME" --with-source --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait ocirepository "$COMPONENT_NAME" --for=condition=Ready --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait kustomization "$COMPONENT_NAME" --for=condition=Ready --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait deploy --all --for=condition=Available --timeout=5m
assert_revisions "to@${to_digest}"
assert_controllers

# Step 5: Verify operator bootstrap recovery on a self-managed cluster.
# Because kustomize-controller owns Server-Side Apply fields on the controller
# Deployments and ResourceQuota after handoff, reapplying the static manifest
# requires --force-conflicts; reconciling afterward proves Flux cleanly reclaims
# management without drift or SSA errors.
echo "🩺 [5/5] Verifying Server-Side Apply bootstrap recovery..."
kubectl --context "$kube_context" apply --server-side --force-conflicts -f "$FLUX_BOOTSTRAP_MANIFEST"
kubectl --context "$kube_context" wait crd -l app.kubernetes.io/part-of=flux \
  --for=condition=Established --timeout=2m
kubectl --context "$kube_context" -n flux-system \
  wait deploy --all --for=condition=Available --timeout=3m
flux --context "$kube_context" -n flux-system \
  reconcile kustomization "$COMPONENT_NAME" --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait kustomization "$COMPONENT_NAME" --for=condition=Ready --timeout=5m
assert_revisions "to@${to_digest}"
assert_controllers

echo "✅ upgrade (${baseline_ref} → ${COMPONENT_TAG}/${UPSTREAM_TAG}) and SSA recovery passed (${to_digest})"
