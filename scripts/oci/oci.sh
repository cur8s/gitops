#!/usr/bin/env bash
# Own the OCI artifact contract for this component: reproducible packaging/push,
# push-auth preflight, immutability preflight, and post-publish verification.
#
# Cur8s verifies a release against a disposable local k3d registry and then
# publishes it separately to CUR8S_REGISTRY. Keeping push and verification in
# one helper keeps the revision format and cur8s.io/* annotation contract in one
# place so the writer and verifier stay in sync and both pushes produce the
# exact same manifest digest.
#
# Run by dev:update, auth:check:oci, release:status, release:list:oci,
# release:publish:{oci,gh}, scripts/cluster/install-component.sh, and
# scripts/cluster/verify-upgrade.sh; not a mise task.
#
#   scripts/oci/oci.sh push <registry> <tag> [artifact_dir] [revision]
#   scripts/oci/oci.sh check-auth
#   scripts/oci/oci.sh require-absent
#   scripts/oci/oci.sh test-digest
#   scripts/oci/oci.sh publish-release
#   scripts/oci/oci.sh verify-published <tested_digest>
#   scripts/oci/oci.sh list-tags
#
# Push, test-digest, publish-release, and verify-published print a bare digest to
# stdout and log progress to stderr. List-tags prints its table to stdout.
set -euo pipefail
: "${CUR8S_REGISTRY:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_SOURCE:?must be set (mise.toml [env]); run through mise}"
: "${UPSTREAM_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_DOCS:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 push <registry> <tag> [artifact_dir] [revision] | check-auth | require-absent | test-digest | publish-release | verify-published <tested_digest> | list-tags" >&2
  exit 1
}

if [[ $# -lt 1 || $# -gt 5 ]]; then
  usage
fi

tmp_dirs=()
oras_flags=()
cleanup() {
  local dir
  if [[ ${#tmp_dirs[@]} -gt 0 ]]; then
    for dir in "${tmp_dirs[@]}"; do
      if [[ -n "$dir" ]]; then
        rm -rf "$dir"
      fi
    done
  fi
}
trap cleanup EXIT

# This helper talks to both disposable local registries (k3d dev/verify, which
# run anonymous plain HTTP) and remote production registries (such as ghcr.io,
# which use HTTPS and the caller's credentials). For localhost registries,
# isolate Docker auth with a throwaway empty config so host credential helpers
# (like Docker Desktop's credsStore) do not try to authenticate against
# localhost and hang indefinitely.
configure_registry() {
  local registry="$1"
  if [[ "$registry" == localhost:* || "$registry" == 127.0.0.1:* ]]; then
    oras_flags=(--plain-http)
    local tmp_docker_config
    tmp_docker_config="$(mktemp -d)"
    tmp_dirs+=("$tmp_docker_config")
    export DOCKER_CONFIG="$tmp_docker_config"
    echo '{"auths":{}}' > "$tmp_docker_config/config.json"
  fi
}

# Read Basic auth credentials for a registry host from the active Docker config,
# supporting credHelpers, credsStore (e.g. Docker Desktop / macOS Keychain), and
# inline auths (typical in CI). Prints base64("username:secret") on stdout so
# callers can pass it to curl over stdin without exposing secrets in process args.
read_docker_basic_auth() {
  local registry_host="$1"
  local docker_config_dir="${DOCKER_CONFIG:-${HOME}/.docker}"
  local config_file="${docker_config_dir}/config.json"

  if [[ ! -f "$config_file" ]]; then
    return 1
  fi

  local helper
  helper="$(jq -r --arg host "$registry_host" \
    '.credHelpers[$host] // .credHelpers["https://" + $host] // .credsStore // empty' \
    "$config_file")"

  if [[ -n "$helper" ]]; then
    local helper_bin="docker-credential-${helper}"
    if ! command -v "$helper_bin" >/dev/null 2>&1; then
      echo "❌ Docker credential helper '${helper_bin}' not found on PATH" >&2
      return 1
    fi
    local cred_json
    if ! cred_json="$(printf '%s\n' "$registry_host" | "$helper_bin" get 2>/dev/null)"; then
      return 1
    fi
    local username
    local secret
    username="$(jq -r '.Username // empty' <<<"$cred_json")"
    secret="$(jq -r '.Secret // empty' <<<"$cred_json")"
    if [[ -z "$username" || -z "$secret" ]]; then
      return 1
    fi
    echo "   Docker auth: ${helper_bin} (user: ${username})" >&2
    printf '%s:%s' "$username" "$secret" | openssl base64 -A
    return 0
  fi

  local inline_auth
  inline_auth="$(jq -r --arg host "$registry_host" \
    '.auths[$host].auth // .auths["https://" + $host].auth // empty' \
    "$config_file")"
  if [[ -n "$inline_auth" ]]; then
    local decoded_user
    decoded_user="$(printf '%s' "$inline_auth" | openssl base64 -d -A 2>/dev/null | cut -d: -f1 || true)"
    echo "   Docker auth: ${config_file} (user: ${decoded_user:-unknown})" >&2
    printf '%s' "$inline_auth"
    return 0
  fi

  return 1
}

# Verify that the caller has push permission to CUR8S_REGISTRY/COMPONENT_NAME
# before running expensive cluster verification in release:publish:oci.
#
# Reading/checking tags (oras resolve) succeeds on public repos even when a
# token lacks write:packages, so we probe push permission using the standard
# OCI Distribution v2 upload initiation endpoint (0 bytes) and immediately
# DELETE the empty upload session on 202 Accepted. No blob, manifest, or tag is
# committed to the registry.
check_auth() {
  local registry_host="${CUR8S_REGISTRY%%/*}"
  local repo_path
  if [[ "$CUR8S_REGISTRY" == */* ]]; then
    repo_path="${CUR8S_REGISTRY#*/}/${COMPONENT_NAME}"
  else
    repo_path="${COMPONENT_NAME}"
  fi

  local scheme="https"
  if [[ "$CUR8S_REGISTRY" == localhost:* || "$CUR8S_REGISTRY" == 127.0.0.1:* ]]; then
    scheme="http"
  fi

  echo "🔎 Checking OCI push auth (dry-run — no artifact or tag pushed)" >&2
  echo "   Registry:    ${registry_host}" >&2
  echo "   Repository:  ${CUR8S_REGISTRY}/${COMPONENT_NAME}" >&2

  local probe_dir
  probe_dir="$(mktemp -d)"
  tmp_dirs+=("$probe_dir")

  local upload_url="${scheme}://${registry_host}/v2/${repo_path}/blobs/uploads/"
  local auth_header=""

  if [[ "$scheme" == "http" ]]; then
    echo "   Docker auth: anonymous (local plain HTTP)" >&2
  else
    local basic_auth
    if ! basic_auth="$(read_docker_basic_auth "$registry_host")"; then
      echo "   Docker auth: none found" >&2
      echo "❌ Not logged in to ${registry_host}" >&2
      if [[ "$registry_host" == "ghcr.io" ]]; then
        echo "   Log in with a token that has write:packages scope:" >&2
        echo "   gh auth refresh -h github.com -s write:packages" >&2
        echo "   gh auth token | docker login ghcr.io -u \"\$(gh api user -q .login)\" --password-stdin" >&2
      else
        echo "   Run: docker login ${registry_host}" >&2
      fi
      exit 1
    fi

    # Discover the registry's Bearer token endpoint via the standard /v2/ challenge.
    local v2_headers="${probe_dir}/v2.headers"
    local v2_status
    v2_status="$(curl -sS -D "$v2_headers" -o /dev/null -w '%{http_code}' "${scheme}://${registry_host}/v2/")"

    if [[ "$v2_status" == "401" ]]; then
      local challenge
      challenge="$(grep -i '^www-authenticate:' "$v2_headers" | tr -d '\r' | head -n 1 || true)"
      if [[ "$challenge" =~ [Bb]earer ]]; then
        local realm=""
        local service=""
        if [[ "$challenge" =~ realm=\"([^\"]+)\" ]]; then
          realm="${BASH_REMATCH[1]}"
        fi
        if [[ "$challenge" =~ service=\"([^\"]+)\" ]]; then
          service="${BASH_REMATCH[1]}"
        fi
        if [[ -z "$realm" ]]; then
          echo "❌ could not parse Bearer realm from ${registry_host}/v2/ challenge" >&2
          exit 1
        fi

        local token_url="${realm}?scope=repository:${repo_path}:pull,push"
        if [[ -n "$service" ]]; then
          token_url="${realm}?service=${service}&scope=repository:${repo_path}:pull,push"
        fi

        local token_body="${probe_dir}/token.json"
        local token_status
        token_status="$(printf 'header = "Authorization: Basic %s"\n' "$basic_auth" \
          | curl -sS -K - -o "$token_body" -w '%{http_code}' "$token_url")"
        if [[ "$token_status" != "200" ]]; then
          local token_err
          token_err="$(jq -r '.errors[0].message // empty' "$token_body" 2>/dev/null || true)"
          echo "❌ ${registry_host} rejected push token request (HTTP ${token_status}${token_err:+: $token_err})" >&2
          exit 1
        fi

        local bearer_token
        bearer_token="$(jq -r '.token // .access_token // empty' "$token_body")"
        if [[ -z "$bearer_token" ]]; then
          echo "❌ ${registry_host} token response did not include a token" >&2
          exit 1
        fi
        auth_header="Authorization: Bearer ${bearer_token}"
      else
        auth_header="Authorization: Basic ${basic_auth}"
      fi
    elif [[ "$v2_status" != "200" ]]; then
      echo "❌ unexpected HTTP ${v2_status} from ${scheme}://${registry_host}/v2/" >&2
      exit 1
    fi
  fi

  # Initiate an empty blob upload session (0 bytes) to confirm push scope, then
  # immediately cancel the upload session on 202 Accepted.
  local post_headers="${probe_dir}/post.headers"
  local post_body="${probe_dir}/post.body"
  local post_status
  if [[ -n "$auth_header" ]]; then
    post_status="$(printf 'header = "%s"\n' "$auth_header" \
      | curl -sS -K - -X POST -H 'Content-Length: 0' \
        -D "$post_headers" -o "$post_body" -w '%{http_code}' "$upload_url")"
  else
    post_status="$(curl -sS -X POST -H 'Content-Length: 0' \
      -D "$post_headers" -o "$post_body" -w '%{http_code}' "$upload_url")"
  fi

  if [[ "$post_status" == "202" ]]; then
    local location
    location="$(grep -i '^location:' "$post_headers" | tr -d '\r' | head -n 1 | sed 's/^[^:]*:[[:space:]]*//' || true)"
    if [[ -n "$location" ]]; then
      local cancel_url="$location"
      if [[ "$cancel_url" == /* ]]; then
        cancel_url="${scheme}://${registry_host}${cancel_url}"
      fi
      if [[ -n "$auth_header" ]]; then
        printf 'header = "%s"\n' "$auth_header" | curl -sS -K - -X DELETE -o /dev/null "$cancel_url" || true
      else
        curl -sS -X DELETE -o /dev/null "$cancel_url" || true
      fi
    fi
    echo "✅ Push authentication verified for ${CUR8S_REGISTRY}/${COMPONENT_NAME} (dry-run — nothing written)" >&2
    return 0
  fi

  local err_msg
  err_msg="$(jq -r '.errors[0].message // empty' "$post_body" 2>/dev/null || true)"
  echo "❌ Push permission denied (HTTP ${post_status}${err_msg:+: $err_msg})" >&2
  if [[ "$registry_host" == "ghcr.io" ]]; then
    echo "   Your ghcr.io token needs the write:packages scope:" >&2
    echo "   gh auth refresh -h github.com -s write:packages" >&2
    echo "   gh auth token | docker login ghcr.io -u \"\$(gh api user -q .login)\" --password-stdin" >&2
  fi
  exit 1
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

# Publish rendered/ as a deterministic OCI artifact so that testing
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
# running (via oras or Flux's OCIRepository status) without adding
# non-Kubernetes files to rendered/.
push_artifact() {
  local registry="$1"
  local artifact_tag="$2"
  local artifact_dir="${3:-rendered}"
  local revision="${4:-}"
  if [[ ! -d "$artifact_dir" ]]; then
    echo "❌ $artifact_dir/ not rendered (run 'mise run build:render')" >&2
    exit 1
  fi

  configure_registry "$registry"

  local artifact_url
  local push_json
  local digest
  artifact_url="oci://${registry}/${COMPONENT_NAME}:${artifact_tag}"
  if [[ -z "$revision" ]]; then
    revision="$(resolve_revision)"
  fi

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

# Test the payload extracted from the release tag. For OCI publication, push
# that same directory and verify the registry serves the tested digest.
release_artifact() {
  local action="$1"
  local release_commit release_dir artifact_dir revision digest_file tested_digest pushed_digest
  release_commit="$(git rev-parse --verify "refs/tags/${COMPONENT_TAG}^{commit}")"
  release_dir="$(mktemp -d)"
  tmp_dirs+=("$release_dir")
  git archive "$release_commit" rendered | tar -x -C "$release_dir"

  artifact_dir="${release_dir}/rendered"
  revision="${COMPONENT_TAG}@sha1:${release_commit}"
  digest_file="${release_dir}/digest"
  : > "$digest_file"
  VERIFY_ARTIFACT_DIR="$artifact_dir" VERIFY_ARTIFACT_REVISION="$revision" \
    VERIFY_DIGEST_FILE="$digest_file" mise run verify:install >&2

  tested_digest="$(cat "$digest_file")"
  if [[ ! "$tested_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "❌ verify:install did not record a valid tested OCI digest (${tested_digest:-<empty>})" >&2
    exit 1
  fi

  if [[ "$action" == publish-release ]]; then
    pushed_digest="$("$0" push "$CUR8S_REGISTRY" "$COMPONENT_TAG" "$artifact_dir" "$revision")"
    if [[ "$pushed_digest" != "$tested_digest" ]]; then
      echo "❌ pushed OCI digest ${pushed_digest} does not match tested digest ${tested_digest}" >&2
      exit 1
    fi
    verify_published "$tested_digest" >/dev/null
  fi

  echo "$tested_digest"
}

# Verify the tested digest and release annotations after OCI publication and
# before creating the GitHub Release. Return the verified digest for the notes.
# Fetching the manifest by @digest rather than :tag ensures we inspect the exact
# immutable object just resolved rather than racing with a mutable tag lookup.
verify_published() {
  local expected_digest="$1"
  if [[ ! "$expected_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
    echo "❌ invalid tested OCI digest (${expected_digest:-<empty>})" >&2
    exit 1
  fi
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

  if [[ "$remote_digest" != "$expected_digest" ]]; then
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

# List all published OCI tags in CUR8S_REGISTRY/COMPONENT_NAME sorted newest
# SemVer first, with upstream provenance, Git revision, payload size, and
# immutable manifest digest inspected via oras.
list_tags() {
  configure_registry "$CUR8S_REGISTRY"

  local oci_repo="${CUR8S_REGISTRY}/${COMPONENT_NAME}"
  echo "OCI artifacts (${oci_repo})"

  local tags_output
  local status=0
  tags_output="$(oras repo tags "${oras_flags[@]}" "$oci_repo" 2>&1)" || status=$?
  if [[ "$status" -ne 0 ]]; then
    if grep -Eqi 'not found|manifest unknown|name unknown' <<<"$tags_output"; then
      echo "  (none — repository does not yet exist)"
      return 0
    fi
    echo "❌ failed to list OCI tags for ${oci_repo}: ${tags_output}" >&2
    exit 1
  fi

  local sorted_tags
  sorted_tags="$(jq -rn --arg raw "$tags_output" '
    def sort_key($t):
      if ($t | test("^v?[0-9]+\\.[0-9]+\\.[0-9]+$")) then
        ($t | sub("^v"; "") | split(".") | map(tonumber)) as $v
        | [0, -$v[0], -$v[1], -$v[2], $t]
      else
        [1, 0, 0, 0, $t]
      end;
    $raw | split("\n") | map(select(length > 0)) | sort_by(sort_key(.)) | .[]
  ')"

  if [[ -z "$sorted_tags" ]]; then
    echo "  (none)"
    return 0
  fi

  local rows
  rows="$(printf 'TAG\tUPSTREAM\tREVISION\tSIZE\tDIGEST\n')"
  local tag
  local digest
  local manifest_json
  local row
  while IFS= read -r tag; do
    if [[ -z "$tag" ]]; then
      continue
    fi
    digest="$(oras resolve "${oras_flags[@]}" "${oci_repo}:${tag}")"
    manifest_json="$(oras manifest fetch "${oras_flags[@]}" "${oci_repo}@${digest}")"
    row="$(jq -r --arg tag "$tag" --arg digest "$digest" '
      def fmt_bytes:
        if . >= 1048576 then "\((. / 1048576 * 10 | round) / 10) MB"
        elif . >= 1024 then "\((. / 1024 * 10 | round) / 10) KB"
        else "\(.) B"
        end;
      (.annotations["cur8s.io/upstream-version"] // "-") as $upstream
      | ((.annotations["org.opencontainers.image.revision"] // "-")
          | sub("@sha1:(?<sha>[0-9a-f]{7})[0-9a-f]{33}$"; "@sha1:\(.sha)")) as $rev
      | (((.layers // []) | map(.size // 0) | add) // 0 | fmt_bytes) as $size
      | "\($tag)\t\($upstream)\t\($rev)\t\($size)\t\($digest)"
    ' <<<"$manifest_json")"
    rows="${rows}"$'\n'"${row}"
  done <<<"$sorted_tags"

  printf '%s\n' "$rows" | column -t -s $'\t' | sed 's/^/  /'
}

case "$1" in
  push)
    if [[ $# -lt 3 || $# -gt 5 ]]; then
      usage
    fi
    push_artifact "$2" "$3" "${4:-}" "${5:-}"
    ;;
  check-auth)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    check_auth
    ;;
  require-absent)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    require_absent
    ;;
  test-digest|publish-release)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    release_artifact "$1"
    ;;
  verify-published)
    if [[ $# -ne 2 ]]; then
      usage
    fi
    verify_published "$2"
    ;;
  list-tags)
    if [[ $# -ne 1 ]]; then
      usage
    fi
    list_tags
    ;;
  *) usage ;;
esac
