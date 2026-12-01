#!/usr/bin/env bash
# Install Flux and this component into an existing local cluster from an OCI payload directory.
# Runs Flux preflight checks, bootstraps Flux from FLUX_BOOTSTRAP_MANIFEST, waits for
# Flux CRDs and controller Deployments to become ready, pushes the rendered artifact to
# the cluster's local OCI registry, applies FLUX_SYNC_PATH, waits until all Flux
# sources and Kustomizations in flux-system report Ready, and verifies Flux reconciled
# the exact pushed OCI manifest digest. The verify cluster also checks the controller
# Deployments against UPSTREAM_TAG before writing any requested verification digest.
# Run by dev:create and verify:install after scripts/cluster/cluster.sh create; not a mise task.
#
#   scripts/cluster/install-component.sh dev|verify [artifact_dir] [revision]
set -euo pipefail
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${KUBECONFIG:?must be set (mise.toml [env]); run through mise}"
: "${FLUX_BOOTSTRAP_MANIFEST:?must be set (mise.toml [env]); run through mise}"
: "${FLUX_SYNC_PATH:?must be set (mise.toml [env]); run through mise}"

if [[ $# -lt 1 || $# -gt 3 ]]; then
  echo "usage: $0 dev|verify [artifact_dir] [revision]" >&2
  exit 1
fi

# Target cluster (dev|verify); also used as the local OCI tag in its isolated registry.
target_cluster="$1"
artifact_tag="$target_cluster"
artifact_dir="${2:-rendered}"
revision="${3:-}"

# Run Flux preflight checks before bootstrapping controller manifests.
# Server-side apply handles the large CRDs cleanly.
# Wait for Flux CRDs to be Established and controller Deployments Available
# before creating any Flux custom resources.
kube_context="$(scripts/cluster/cluster.sh context "$target_cluster")"
flux --context "$kube_context" check --pre
kubectl --context "$kube_context" apply --server-side -f "$FLUX_BOOTSTRAP_MANIFEST"
kubectl --context "$kube_context" wait crd -l app.kubernetes.io/part-of=flux \
  --for=condition=Established --timeout=2m
kubectl --context "$kube_context" -n flux-system \
  wait deploy --all --for=condition=Available --timeout=3m

# Push the rendered artifact from the host to the cluster's local registry
# (localhost:<port>) before creating the OCIRepository so Flux finds it immediately.
registry_host_address="$(scripts/cluster/cluster.sh registry-host-address "$target_cluster")"
pushed_digest="$(scripts/oci/oci.sh push "$registry_host_address" "$artifact_tag" "$artifact_dir" "$revision")"

# Point Flux (inside the cluster) at that same local registry via its in-cluster
# address (<cluster>-registry:5000), then apply the repo's declarative sync manifests.
registry_cluster_address="$(scripts/cluster/cluster.sh registry-cluster-address "$target_cluster")"
oci_repository_url="oci://${registry_cluster_address}/${COMPONENT_NAME}"
flux --context "$kube_context" create source oci "$COMPONENT_NAME" \
  --url "$oci_repository_url" \
  --tag "$artifact_tag" --insecure --interval 1m
kubectl --context "$kube_context" apply -f "$FLUX_SYNC_PATH"

# Wait for every source and Kustomization in this disposable cluster to converge.
kubectl --context "$kube_context" -n flux-system \
  wait ocirepository --all --for=condition=Ready --timeout=5m
kubectl --context "$kube_context" -n flux-system \
  wait kustomization --all --for=condition=Ready --timeout=5m

# Assert that both the OCIRepository and self-management Kustomization converged
# on the exact pushed OCI manifest digest.
expected_revision="${artifact_tag}@${pushed_digest}"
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

if [[ "$target_cluster" == verify ]]; then
  scripts/cluster/check-controllers.sh "$kube_context"
fi

if [[ -n "${VERIFY_DIGEST_FILE:-}" ]]; then
  printf '%s\n' "$pushed_digest" > "$VERIFY_DIGEST_FILE"
fi

echo "✅ $COMPONENT_NAME installed on $target_cluster ($kube_context, $pushed_digest)"
