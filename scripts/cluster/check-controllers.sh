#!/usr/bin/env bash
# Check the Flux controller Deployments against the pinned upstream version.
# Run by install-component.sh for verify:install and by verify-upgrade.sh
# after upgrade and recovery.
#
#   scripts/cluster/check-controllers.sh <kube_context>
set -euo pipefail
: "${KUBECONFIG:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <kube_context>" >&2
  exit 1
fi
kube_context="$1"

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
