#!/usr/bin/env bash
# Own the lifecycle and addressing of this repository's disposable local k3d
# clusters (dev and verify).
#
# Keeping two isolated clusters (<component>-dev and <component>-verify), each
# with its own local OCI registry and the repo-local KUBECONFIG, lets
# interactive development and clean-room end-to-end verification run side by
# side without sharing state, colliding on host ports, or touching any cluster
# this repository did not create.
#
# Run by dev:*, verify:*, scripts/cluster/install-component.sh, and
# scripts/cluster/verify-upgrade.sh; not a mise task.
#
#   scripts/cluster/cluster.sh create|delete|status|registry-host-address|registry-cluster-address|context dev|verify
set -euo pipefail
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
# Require the repo-local kubeconfig so k3d never writes to ~/.kube/config.
: "${KUBECONFIG:?must be set (mise.toml [env]); run through mise}"
: "${KUBERNETES_VERSION:?must be set (mise.toml [env]); run through mise}"
: "${K3S_IMAGE:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 create|delete|status|registry-host-address|registry-cluster-address|context dev|verify" >&2
  exit 1
}
[[ $# -eq 2 ]] || usage
case "$2" in dev | verify) ;; *) usage ;; esac
cluster_name="$COMPONENT_NAME-$2"
kube_context="k3d-$cluster_name"
registry_container="$cluster_name-registry"

# Look up the ephemeral host port Docker assigned to this cluster's registry.
# Letting k3d pick an open host port instead of hard-coding one lets dev,
# verify, and other local clusters coexist without port conflicts. Host tools
# push via this localhost:<port> address, while Flux inside the cluster pulls
# from the stable in-cluster name <registry_container>:5000.
registry_host_address() {
  local port
  port="$(docker inspect -f '{{(index .NetworkSettings.Ports "5000/tcp" 0).HostPort}}' "$registry_container")"
  echo "localhost:$port"
}

# Provision a fresh cluster and registry from the pinned Kubernetes runtime so
# local runs always start from a known-clean state (fails if the cluster
# already exists so stale state is never reused silently).
create() {
  # k3d waits for the Kubernetes API server before returning, and wires the
  # cluster's containerd to trust the dedicated local registry container.
  k3d cluster create "$cluster_name" \
    --config scripts/cluster/k3d-config.yaml \
    --image "$K3S_IMAGE" \
    --registry-create "$registry_container"

  # End-to-end verification is our Kubernetes compatibility boundary, so prove
  # both the pinned kubectl client and the live API server actually match
  # KUBERNETES_VERSION before installing any manifests (k3s appends a +k3s...
  # packaging suffix to the server version).
  local version_json client_version server_version expected_version
  expected_version="v${KUBERNETES_VERSION}"
  version_json="$(kubectl --context "$kube_context" version -o json)"
  client_version="$(jq -r '.clientVersion.gitVersion' <<<"$version_json")"
  server_version="$(jq -r '.serverVersion.gitVersion' <<<"$version_json")"
  echo "ℹ️  kubernetes versions: client=$client_version server=$server_version (expected $expected_version)"
  if [[ "$client_version" != "$expected_version" ]]; then
    echo "❌ kubectl client version $client_version does not match expected $expected_version" >&2
    exit 1
  fi
  if [[ "$server_version" != "$expected_version" && "$server_version" != "${expected_version}+"* ]]; then
    echo "❌ Kubernetes server version $server_version does not match expected $expected_version (+k3s suffix allowed)" >&2
    exit 1
  fi

  # k3d waits for the API server, not the sidecar registry container. Block
  # until /v2/ responds so the immediate OCI push during installation cannot
  # race with registry startup.
  local address
  address="$(registry_host_address)"
  curl -sf --retry 30 --retry-delay 2 --retry-all-errors "http://$address/v2/" >/dev/null
  echo "✅ cluster $cluster_name (context $kube_context), registry $address (in-cluster $registry_container:5000)"
}

# Tear down the cluster and its attached registry/network. Succeeds even when
# the cluster is already gone so cleanup tasks are safe to re-run after failed
# or partial runs.
delete() {
  k3d cluster delete "$cluster_name"
}

# Report whether the cluster exists and whether its API and registry are
# reachable. Fails only when the cluster does not exist so verify:install and
# verify:upgrade can use the exit code to detect leftover verify clusters,
# while dev:status can still diagnose a stopped or unhealthy cluster without
# aborting.
status() {
  k3d cluster list "$cluster_name"
  if kubectl --context "$kube_context" get nodes >/dev/null 2>&1; then
    echo "api: reachable"
  else
    echo "api: unreachable"
  fi
  local address
  if address="$(registry_host_address 2>/dev/null)"; then
    echo "registry: $address (in-cluster $registry_container:5000)"
  else
    echo "registry: not running"
  fi
}

case "$1" in
  create) create ;;
  delete) delete ;;
  status) status ;;
  registry-host-address) registry_host_address ;;
  registry-cluster-address) echo "$registry_container:5000" ;;
  context) echo "$kube_context" ;;
  *) usage ;;
esac
