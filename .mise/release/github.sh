#!/usr/bin/env bash
# Own the GitHub Release distribution channel: immutability preflight, release
# creation with the static install.yaml bootstrap asset, and download
# verification.
#
# A bare cluster needs static YAML (install.yaml) to bootstrap Flux before Flux
# can reconcile the OCI artifact. Both channels must ship the exact same
# rendered bytes (FLUX_BOOTSTRAP_MANIFEST) under the same vX.Y.Z tag, and the
# GitHub Release notes record the already-verified OCI manifest digest so
# operators can pin both channels to the same release.
#
# Run by release:publish:gh; not a mise task.
#
#   .mise/release/github.sh require-absent
#   .mise/release/github.sh publish <oci_digest>
#   .mise/release/github.sh verify-asset
set -euo pipefail
: "${CUR8S_REGISTRY:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_DOCS:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${FLUX_BOOTSTRAP_MANIFEST:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 require-absent | publish <oci_digest> | verify-asset" >&2
  exit 1
}

if [[ $# -lt 1 || $# -gt 2 ]]; then
  usage
fi

# gh is an unmanaged host prerequisite (authenticated locally by the developer
# or via GITHUB_TOKEN in CI); fail fast with a clear message if it is absent.
if ! command -v gh >/dev/null 2>&1; then
  echo "❌ gh CLI is required on the host to manage GitHub Releases" >&2
  exit 1
fi

# Derive the canonical <owner>/<repo> slug from COMPONENT_SOURCE and pass it
# explicitly via -R so gh never guesses the target repository from local Git
# remotes (such as forks or secondary remotes).
repo_slug="${COMPONENT_SOURCE#https://github.com/}"
repo_slug="${repo_slug%.git}"
repo_slug="${repo_slug%/}"
if [[ "$repo_slug" == "$COMPONENT_SOURCE" || "$repo_slug" != */* ]]; then
  echo "❌ COMPONENT_SOURCE '${COMPONENT_SOURCE}' is not a GitHub repository URL" >&2
  exit 1
fi

tmp_dir=""
cleanup() {
  if [[ -n "$tmp_dir" ]]; then
    rm -rf "$tmp_dir"
  fi
}
trap cleanup EXIT

# Enforce release immutability before writing anything: once GitHub Release
# COMPONENT_TAG exists, never overwrite or edit it. Require an explicit 404 /
# "release not found" response rather than treating any non-zero exit as absent
# so expired gh auth or API failures abort instead of looking like a free tag.
require_absent() {
  local output
  local status=0
  output="$(gh release view "$COMPONENT_TAG" -R "$repo_slug" --json tagName 2>&1)" || status=$?
  if [[ "$status" -eq 0 ]]; then
    echo "❌ GitHub Release ${COMPONENT_TAG} already exists on ${repo_slug}" >&2
    exit 1
  fi
  if grep -Eqi 'release not found|HTTP 404' <<<"$output"; then
    echo "✅ GitHub Release ${COMPONENT_TAG} does not yet exist on ${repo_slug}"
    return 0
  fi
  echo "❌ failed to check GitHub Release ${COMPONENT_TAG} on ${repo_slug}: ${output}" >&2
  exit 1
}

# Create the GitHub Release and attach the exact committed bootstrap manifest
# under the stable consumer-facing asset name "install.yaml" without
# re-rendering. Records both the verified OCI manifest digest and install.yaml
# SHA-256 (via openssl, which is portable across macOS and Linux) in the notes,
# and passes --verify-tag so GitHub refuses to create a tag implicitly if
# release:publish:git has not already pushed COMPONENT_TAG.
publish() {
  local oci_digest="$1"
  if [[ ! "$oci_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "❌ invalid OCI digest '${oci_digest}'" >&2
    exit 1
  fi
  if [[ ! -f "$FLUX_BOOTSTRAP_MANIFEST" ]]; then
    echo "❌ bootstrap manifest missing: ${FLUX_BOOTSTRAP_MANIFEST}" >&2
    exit 1
  fi

  tmp_dir="$(mktemp -d)"
  cp "$FLUX_BOOTSTRAP_MANIFEST" "${tmp_dir}/install.yaml"

  local install_sha256
  install_sha256="$(openssl dgst -sha256 "${tmp_dir}/install.yaml" | awk '{print $NF}')"

  local notes
  notes=$(cat <<NOTES
Cur8s \`${COMPONENT_NAME}\` capability package release \`${COMPONENT_TAG}\`.

- **OCI artifact:** \`oci://${CUR8S_REGISTRY}/${COMPONENT_NAME}:${COMPONENT_TAG}\`
- **OCI manifest digest:** \`${CUR8S_REGISTRY}/${COMPONENT_NAME}@${oci_digest}\`
- **Bootstrap asset:** \`install.yaml\` (\`sha256:${install_sha256}\`)
- **Upstream:** ${UPSTREAM_SOURCE} (\`${UPSTREAM_TAG}\`)
- **Documentation:** ${COMPONENT_DOCS}
NOTES
)

  gh release create "$COMPONENT_TAG" "${tmp_dir}/install.yaml" \
    -R "$repo_slug" \
    --verify-tag \
    --title "${COMPONENT_NAME} ${COMPONENT_TAG}" \
    --notes "$notes"
  echo "✅ created GitHub Release ${COMPONENT_TAG} on ${repo_slug} with install.yaml (sha256:${install_sha256})"
}

# Post-publish verification: download install.yaml back from GitHub and assert
# it is byte-for-byte identical to FLUX_BOOTSTRAP_MANIFEST, proving the static
# bootstrap channel serves the exact same bytes packaged into the OCI artifact.
verify_asset() {
  if [[ ! -f "$FLUX_BOOTSTRAP_MANIFEST" ]]; then
    echo "❌ bootstrap manifest missing: ${FLUX_BOOTSTRAP_MANIFEST}" >&2
    exit 1
  fi

  tmp_dir="$(mktemp -d)"

  gh release download "$COMPONENT_TAG" \
    -R "$repo_slug" \
    --pattern "install.yaml" \
    --dir "$tmp_dir"

  if ! cmp -s "$FLUX_BOOTSTRAP_MANIFEST" "${tmp_dir}/install.yaml"; then
    echo "❌ downloaded install.yaml from GitHub Release ${COMPONENT_TAG} does not match ${FLUX_BOOTSTRAP_MANIFEST}" >&2
    exit 1
  fi

  local install_sha256
  install_sha256="$(openssl dgst -sha256 "${tmp_dir}/install.yaml" | awk '{print $NF}')"
  echo "✅ verified GitHub Release ${COMPONENT_TAG} install.yaml matches ${FLUX_BOOTSTRAP_MANIFEST} (sha256:${install_sha256})"
}

case "$1" in
  require-absent)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    require_absent
    ;;
  publish)
    if [[ $# -ne 2 ]]; then
      usage
    fi
    publish "$2"
    ;;
  verify-asset)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    verify_asset
    ;;
  *) usage ;;
esac
