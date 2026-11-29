#!/usr/bin/env bash
# Inspect and verify published OCI artifacts in CUR8S_REGISTRY via oras.
# Run by release:publish:{oci,gh}; not a mise task.
#
#   .mise/release/oci.sh require-absent
#   .mise/release/oci.sh verify-published [expected_digest]
set -euo pipefail
: "${CUR8S_REGISTRY:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_DOCS:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 require-absent | verify-published [expected_digest]" >&2
  exit 1
}

if [[ $# -lt 1 || $# -gt 2 ]]; then
  usage
fi

oci_repo="${CUR8S_REGISTRY}/${COMPONENT_NAME}"
oci_tag_ref="${oci_repo}:${COMPONENT_TAG}"
oras_flags=()

# Local ephemeral test registries are anonymous plain HTTP.
if [[ "$CUR8S_REGISTRY" == localhost:* || "$CUR8S_REGISTRY" == 127.0.0.1:* ]]; then
  oras_flags=(--plain-http)
  DOCKER_CONFIG="$(mktemp -d)"
  export DOCKER_CONFIG
  echo '{"auths":{}}' > "$DOCKER_CONFIG/config.json"
  trap 'rm -rf "$DOCKER_CONFIG"' EXIT
fi

require_absent() {
  local output
  local status=0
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

verify_published() {
  local expected_digest="${1:-}"
  local remote_digest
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
  manifest_json="$(oras manifest fetch "${oras_flags[@]}" "${oci_repo}@${remote_digest}")"

  local expected_revision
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
  require-absent)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    require_absent
    ;;
  verify-published)
    verify_published "${2:-}"
    ;;
  *) usage ;;
esac
