#!/usr/bin/env bash
# Push artifacts/rendered/ as a reproducible OCI artifact with cur8s.io/*
# annotations and print the pushed manifest digest (sha256:...) to stdout.
# Run by release:publish:oci, dev:update, and .mise/cluster/install-component.sh;
# not a mise task.
#
#   .mise/cluster/push-artifact.sh <registry> <tag>
set -euo pipefail
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_DOCS:?must be set (mise.toml [env]); run through mise}"

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <registry> <tag>" >&2
  exit 1
fi

artifact_dir="artifacts/rendered"
if [[ ! -d "$artifact_dir" ]]; then
  echo "❌ $artifact_dir/ not rendered (run 'mise run build:render')" >&2
  exit 1
fi

registry="$1"
artifact_tag="$2"

# Local k3d and ephemeral test registries are anonymous. A globally-configured
# docker credential helper (e.g. Docker Desktop's "desktop" credsStore) will
# still be invoked for localhost and can hang indefinitely, so use a throwaway
# config with no credsStore for anonymous auth.
if [[ "$registry" == localhost:* || "$registry" == 127.0.0.1:* ]]; then
  DOCKER_CONFIG="$(mktemp -d)"
  export DOCKER_CONFIG
  echo '{"auths":{}}' > "$DOCKER_CONFIG/config.json"
  trap 'rm -rf "$DOCKER_CONFIG"' EXIT
fi

# Build the destination OCI reference and canonical "<ref>@sha1:<commit>"
# revision string. Prefer exact COMPONENT_TAG over the current branch so branch
# checkouts (laptop) and detached-tag checkouts (CI) produce identical digests.
artifact_url="oci://${registry}/${COMPONENT_NAME}:${artifact_tag}"
head_sha="$(git rev-parse HEAD)"
tag_sha="$(git rev-parse --verify --quiet "refs/tags/${COMPONENT_TAG}^{commit}" || true)"
if [[ -n "$tag_sha" && "$tag_sha" == "$head_sha" ]]; then
  ref="$COMPONENT_TAG"
else
  ref="$(git branch --show-current)"
  if [[ -z "$ref" ]]; then
    ref="$(git describe --tags --exact-match 2>/dev/null || echo HEAD)"
  fi
fi
revision="${ref}@sha1:${head_sha}"

echo "📦 $artifact_url ($revision)" >&2
# Push artifacts/rendered/ reproducibly with canonical OCI manifest metadata so
# repeated pushes from the same commit yield the exact same manifest digest.
push_json="$(flux push artifact "$artifact_url" \
  --path="$artifact_dir" \
  --source="$COMPONENT_SOURCE" \
  --revision="$revision" \
  --annotations="cur8s.io/component=${COMPONENT_NAME}" \
  --annotations="cur8s.io/version=${COMPONENT_TAG}" \
  --annotations="cur8s.io/upstream-source=${UPSTREAM_SOURCE}" \
  --annotations="cur8s.io/upstream-version=${UPSTREAM_TAG}" \
  --annotations="cur8s.io/docs=${COMPONENT_DOCS}" \
  --reproducible \
  --output=json \
  --timeout=5m)"

digest="$(jq -r '.digest // empty' <<<"$push_json")"
if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "❌ unexpected digest from flux push artifact: $push_json" >&2
  exit 1
fi

echo "✅ pushed ${artifact_url}@${digest}" >&2
echo "$digest"
