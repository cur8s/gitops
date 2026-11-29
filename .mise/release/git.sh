#!/usr/bin/env bash
# Validate Git release state and push release tags atomically to origin.
# Run by release:cut and release:publish:{git,oci,gh}; not a mise task.
#
#   .mise/release/git.sh validate-semver|require-cut-ready|require-local-tag|require-origin-tag|push-tag
set -euo pipefail
: "${COMPONENT_VERSION:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 validate-semver|require-cut-ready|require-local-tag|require-origin-tag|push-tag" >&2
  exit 1
}

if [[ $# -ne 1 ]]; then
  usage
fi

validate_semver() {
  local semver_regex='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
  if [[ ! "$COMPONENT_VERSION" =~ $semver_regex ]]; then
    echo "❌ COMPONENT_VERSION '${COMPONENT_VERSION}' is not valid MAJOR.MINOR.PATCH SemVer" >&2
    exit 1
  fi
  if [[ "$COMPONENT_TAG" != "v${COMPONENT_VERSION}" ]]; then
    echo "❌ COMPONENT_TAG '${COMPONENT_TAG}' does not match v${COMPONENT_VERSION}" >&2
    exit 1
  fi
}

require_clean_tree() {
  local status
  status="$(git status --porcelain)"
  if [[ -n "$status" ]]; then
    git status --short >&2
    echo "❌ working tree is not clean — commit or stash changes first" >&2
    exit 1
  fi
}

require_origin_remote() {
  if ! git remote get-url origin >/dev/null 2>&1; then
    echo "❌ Git remote 'origin' is not configured" >&2
    exit 1
  fi
}

query_origin_tag_sha() {
  local lines
  local peeled_sha=""
  local direct_sha=""
  local sha ref
  lines="$(git ls-remote --tags origin "refs/tags/${COMPONENT_TAG}" "refs/tags/${COMPONENT_TAG}^{}")"
  while read -r sha ref; do
    if [[ -z "$sha" ]]; then
      continue
    fi
    if [[ "$ref" == "refs/tags/${COMPONENT_TAG}^{}" ]]; then
      peeled_sha="$sha"
    elif [[ "$ref" == "refs/tags/${COMPONENT_TAG}" ]]; then
      direct_sha="$sha"
    fi
  done <<<"$lines"
  if [[ -n "$peeled_sha" ]]; then
    echo "$peeled_sha"
  else
    echo "$direct_sha"
  fi
}

require_cut_ready() {
  validate_semver
  require_origin_remote

  if git rev-parse --verify --quiet "refs/tags/${COMPONENT_TAG}" >/dev/null; then
    echo "❌ Git tag ${COMPONENT_TAG} already exists locally" >&2
    exit 1
  fi

  local remote_sha
  remote_sha="$(query_origin_tag_sha)"
  if [[ -n "$remote_sha" ]]; then
    echo "❌ Git tag ${COMPONENT_TAG} already exists on origin (${remote_sha})" >&2
    exit 1
  fi

  local status
  local line
  local path
  local mise_modified="false"
  status="$(git status --porcelain)"
  if [[ -n "$status" ]]; then
    while IFS= read -r line; do
      path="${line:3}"
      if [[ "$path" != "mise.toml" ]]; then
        git status --short >&2
        echo "❌ release:cut requires a clean tree or only mise.toml modified" >&2
        exit 1
      fi
      mise_modified="true"
    done <<<"$status"
  fi

  if [[ "$mise_modified" == "true" ]]; then
    local branch
    branch="$(git branch --show-current)"
    if [[ -z "$branch" ]]; then
      echo "❌ cannot commit mise.toml on a detached HEAD — checkout a release branch first" >&2
      exit 1
    fi
  fi

  echo "✅ ready to cut ${COMPONENT_TAG} (version ${COMPONENT_VERSION})"
}

require_local_tag() {
  validate_semver
  require_origin_remote
  require_clean_tree

  local head_sha
  local tag_sha
  head_sha="$(git rev-parse HEAD)"
  tag_sha="$(git rev-parse --verify --quiet "refs/tags/${COMPONENT_TAG}^{commit}" || true)"
  if [[ -z "$tag_sha" ]]; then
    echo "❌ local Git tag ${COMPONENT_TAG} does not exist — run 'mise run release:cut' first" >&2
    exit 1
  fi
  if [[ "$tag_sha" != "$head_sha" ]]; then
    echo "❌ local Git tag ${COMPONENT_TAG} (${tag_sha}) does not point to HEAD (${head_sha})" >&2
    exit 1
  fi

  local remote_sha
  remote_sha="$(query_origin_tag_sha)"
  if [[ -n "$remote_sha" ]]; then
    echo "❌ Git tag ${COMPONENT_TAG} already exists on origin (${remote_sha})" >&2
    exit 1
  fi

  echo "✅ local tag ${COMPONENT_TAG} matches HEAD (${head_sha}) and is absent on origin"
}

require_origin_tag() {
  validate_semver
  require_origin_remote
  require_clean_tree

  local head_sha
  local local_tag_sha
  local remote_tag_sha
  head_sha="$(git rev-parse HEAD)"
  local_tag_sha="$(git rev-parse --verify --quiet "refs/tags/${COMPONENT_TAG}^{commit}" || true)"
  if [[ -z "$local_tag_sha" ]]; then
    echo "❌ local Git tag ${COMPONENT_TAG} does not exist" >&2
    exit 1
  fi
  if [[ "$local_tag_sha" != "$head_sha" ]]; then
    echo "❌ local Git tag ${COMPONENT_TAG} (${local_tag_sha}) does not point to HEAD (${head_sha})" >&2
    exit 1
  fi

  remote_tag_sha="$(query_origin_tag_sha)"
  if [[ -z "$remote_tag_sha" ]]; then
    echo "❌ Git tag ${COMPONENT_TAG} does not exist on origin — run 'mise run release:publish:git' first" >&2
    exit 1
  fi
  if [[ "$remote_tag_sha" != "$head_sha" ]]; then
    echo "❌ origin tag ${COMPONENT_TAG} (${remote_tag_sha}) does not match HEAD (${head_sha})" >&2
    exit 1
  fi

  echo "✅ origin tag ${COMPONENT_TAG} matches clean HEAD (${head_sha})"
}

push_tag() {
  local branch
  branch="$(git branch --show-current)"
  if [[ -n "$branch" ]]; then
    git push --atomic origin "$branch" "refs/tags/${COMPONENT_TAG}"
    echo "✅ pushed branch ${branch} and tag ${COMPONENT_TAG} atomically to origin"
  else
    git fetch --quiet origin
    if ! git branch -r --contains HEAD | grep -q '^[[:space:]]*origin/'; then
      echo "❌ detached HEAD is not reachable from any branch on origin — checkout and push your branch first" >&2
      exit 1
    fi
    git push origin "refs/tags/${COMPONENT_TAG}"
    echo "✅ pushed tag ${COMPONENT_TAG} to origin"
  fi
}

case "$1" in
  validate-semver) validate_semver ;;
  require-cut-ready) require_cut_ready ;;
  require-local-tag) require_local_tag ;;
  require-origin-tag) require_origin_tag ;;
  push-tag) push_tag ;;
  *) usage ;;
esac
