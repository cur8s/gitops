#!/usr/bin/env bash
# Own the OCI artifact contract for this component: reproducible packaging/push,
# immutability preflight, and post-publish verification.
#
# Cur8s verifies a release against a disposable local k3d registry and then
# publishes it separately to CUR8S_REGISTRY. Keeping push and verification in
# one helper keeps the revision format and cur8s.io/* annotation contract in one
# place so the writer and verifier stay in sync and both pushes produce the
# exact same manifest digest.
#
# Run by dev:update, release:publish:{oci,gh}, and .mise/cluster/install-component.sh;
# not a mise task.
#
#   .mise/oci/oci.sh push <registry> <tag>
#   .mise/oci/oci.sh require-absent
#   .mise/oci/oci.sh verify-published [expected_digest]
#
# Human status logs go to stderr so callers can capture stdout as a bare digest.
set -euo pipefail
: "${CUR8S_REGISTRY:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_DOCS:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 push <registry> <tag> | require-absent | verify-published [expected_digest]" >&2
  exit 1
}

if [[ $# -lt 1 || $# -gt 3 ]]; then
  usage
fi

tmp_docker_config=""
oras_flags=()
cleanup() {
  if [[ -n "$tmp_docker_config" ]]; then
    rm -rf "$tmp_docker_config"
  fi
}
trap cleanup EXIT

# This helper talks to both disposable local registries (k3d dev/verify and
# ephemeral tests, which run anonymous plain HTTP) and remote production
# registries (such as ghcr.io, which use HTTPS and the caller's credentials).
# For localhost registries, isolate Docker auth with a throwaway empty config so
# host credential helpers (like Docker Desktop's credsStore) do not try to
# authenticate against localhost and hang indefinitely.
configure_registry() {
  local registry="$1"
  if [[ "$registry" == localhost:* || "$registry" == 127.0.0.1:* ]]; then
    oras_flags=(--plain-http)
    tmp_docker_config="$(mktemp -d)"
    export DOCKER_CONFIG="$tmp_docker_config"
    echo '{"auths":{}}' > "$tmp_docker_config/config.json"
  fi
}

# An OCI manifest digest hashes its annotations, including the Git revision.
# If a laptop checkout on main emitted "main@sha1:..." while a CI detached-tag
# checkout emitted "v0.1.0@sha1:...", the same commit would produce different
# digests and break tested-equals-published verification. Checking whether
# COMPONENT_TAG points to HEAD first ensures every tagged release emits the
# exact same "vX.Y.Z@sha1:<sha>" string regardless of checkout mode, while
# untagged local dev commits still record their branch or HEAD.
resolve_revision() {
  local head_sha
  local tag_sha
  local ref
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
  echo "${ref}@sha1:${head_sha}"
}

# Publish artifacts/rendered/ as a deterministic OCI artifact so that testing
# against a local k3d registry and publishing to CUR8S_REGISTRY produce the
# exact same manifest digest without storing an intermediate archive on disk.
#
# Determinism requires fixing every non-content input to the manifest:
#   - --reproducible freezes file and manifest timestamps to the Unix epoch.
#   - --source uses the canonical URL from mise.toml rather than a machine-local
#     SSH/HTTPS git remote URL.
#   - --revision uses resolve_revision so branch and detached checkouts agree.
#
# cur8s.io/* annotations attach component identity and upstream provenance
# directly to the OCI manifest so operators and clusters can inspect what is
# running (via oras or Flux's OCIRepository status) without embedding metadata
# files inside artifacts/rendered/.
push_artifact() {
  local registry="$1"
  local artifact_tag="$2"
  local artifact_dir="artifacts/rendered"
  if [[ ! -d "$artifact_dir" ]]; then
    echo "❌ $artifact_dir/ not rendered (run 'mise run build:render')" >&2
    exit 1
  fi

  configure_registry "$registry"

  local artifact_url
  local revision
  local push_json
  local digest
  artifact_url="oci://${registry}/${COMPONENT_NAME}:${artifact_tag}"
  revision="$(resolve_revision)"

  echo "📦 $artifact_url ($revision)" >&2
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
}

# Enforce version immutability before running expensive verification or pushing:
# once a release tag exists in CUR8S_REGISTRY, it must never be overwritten.
# Require an explicit "not found" response from the registry rather than
# treating any non-zero exit as absent, so expired credentials or network
# errors fail the preflight instead of looking like an unpublished tag.
require_absent() {
  configure_registry "$CUR8S_REGISTRY"

  local oci_tag_ref
  local output
  local status=0
  oci_tag_ref="${CUR8S_REGISTRY}/${COMPONENT_NAME}:${COMPONENT_TAG}"
  output="$(oras resolve "${oras_flags[@]}" "$oci_tag_ref" 2>&1)" || status=$?
  if [[ "$status" -eq 0 ]]; then
    echo "❌ OCI artifact ${oci_tag_ref} already exists (${output}) — never overwrite a published version" >&2
    exit 1
  fi
  if grep -Eqi 'not found|manifest unknown|name unknown' <<<"$output"; then
    echo "✅ OCI tag ${oci_tag_ref} does not yet exist" >&2
    return 0
  fi
  echo "❌ failed to check ${oci_tag_ref}: ${output}" >&2
  exit 1
}

assert_annotation() {
  local manifest_json="$1"
  local key="$2"
  local expected="$3"
  local actual
  actual="$(jq -r --arg key "$key" '.annotations[$key] // empty' <<<"$manifest_json")"
  if [[ "$actual" != "$expected" ]]; then
    echo "❌ OCI annotation ${key} is '${actual:-<missing>}', expected '${expected}'" >&2
    exit 1
  fi
}

# Confirm that CUR8S_REGISTRY actually serves the expected release artifact for
# the current tagged commit. Called in two places:
#   - After release:publish:oci pushes (with expected_digest set to the digest
#     verified by verify:run), proving the published bytes match what was tested.
#   - Before release:publish:gh creates the GitHub Release (without
#     expected_digest), proving the OCI channel is already published for HEAD
#     and returning its immutable digest to include in the release notes.
#
# Fetching the manifest by @digest rather than :tag ensures we inspect the exact
# immutable object just resolved rather than racing with a mutable tag lookup.
verify_published() {
  local expected_digest="${1:-}"
  configure_registry "$CUR8S_REGISTRY"

  local oci_repo
  local oci_tag_ref
  local remote_digest
  oci_repo="${CUR8S_REGISTRY}/${COMPONENT_NAME}"
  oci_tag_ref="${oci_repo}:${COMPONENT_TAG}"
  remote_digest="$(oras resolve "${oras_flags[@]}" "$oci_tag_ref")"
  if [[ ! "$remote_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "❌ unexpected digest resolved for ${oci_tag_ref}: ${remote_digest}" >&2
    exit 1
  fi

  if [[ -n "$expected_digest" && "$remote_digest" != "$expected_digest" ]]; then
    echo "❌ remote OCI digest ${remote_digest} does not match expected ${expected_digest}" >&2
    exit 1
  fi

  local manifest_json
  local expected_revision
  manifest_json="$(oras manifest fetch "${oras_flags[@]}" "${oci_repo}@${remote_digest}")"
  expected_revision="${COMPONENT_TAG}@sha1:$(git rev-parse HEAD)"

  assert_annotation "$manifest_json" "cur8s.io/component" "$COMPONENT_NAME"
  assert_annotation "$manifest_json" "cur8s.io/version" "$COMPONENT_TAG"
  assert_annotation "$manifest_json" "cur8s.io/upstream-source" "$UPSTREAM_SOURCE"
  assert_annotation "$manifest_json" "cur8s.io/upstream-version" "$UPSTREAM_TAG"
  assert_annotation "$manifest_json" "cur8s.io/docs" "$COMPONENT_DOCS"
  assert_annotation "$manifest_json" "org.opencontainers.image.source" "$COMPONENT_SOURCE"
  assert_annotation "$manifest_json" "org.opencontainers.image.revision" "$expected_revision"

  echo "✅ verified OCI artifact ${oci_tag_ref}@${remote_digest} (${expected_revision})" >&2
  echo "$remote_digest"
}

case "$1" in
  push)
    if [[ $# -ne 3 ]]; then
      usage
    fi
    push_artifact "$2" "$3"
    ;;
  require-absent)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    require_absent
    ;;
  verify-published)
    if [[ $# -gt 2 ]]; then
      usage
    fi
    verify_published "${2:-}"
    ;;
  *) usage ;;
esac
