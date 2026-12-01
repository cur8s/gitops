#!/usr/bin/env bash
# Enforce Git release preconditions and push release tags atomically to origin.
#
# An immutable vX.Y.Z Git tag on origin is the anchor for the whole release
# pipeline: release:cut validates and creates the tag locally, release:publish:git
# publishes it to origin, and release:publish:{oci,gh} refuse to write to any
# downstream channel unless clean HEAD matches that exact tag on origin.
#
# Run by auth:check:git, release:cut, release:status, release:list:git, and
# release:publish:{git,oci,gh}; not a mise task.
#
#   scripts/release/git.sh validate-semver|check-auth|require-cut-ready|require-local-tag|require-origin-tag|push-tag|list-tags
set -euo pipefail
: "${COMPONENT_VERSION:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"

usage() {
  echo "usage: $0 validate-semver|check-auth|require-cut-ready|require-local-tag|require-origin-tag|push-tag|list-tags" >&2
  exit 1
}

if [[ $# -ne 1 ]]; then
  usage
fi

# Reject malformed versions, leading zeros, or mismatched tag prefixes before
# any verification or remote call so Git tags, GitHub Releases, OCI tags, and
# cur8s.io/version annotations always share the exact same vMAJOR.MINOR.PATCH.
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

# Verify push (write) authentication to origin without creating or modifying
# any remote ref. Reading via git ls-remote succeeds anonymously on public
# repositories, so we probe git-receive-pack using git push --dry-run against a
# throwaway ref name with interactive prompts disabled.
check_auth() {
  require_origin_remote

  local remote_url
  local transport="local"
  remote_url="$(git remote get-url origin)"
  if [[ "$remote_url" == https://* || "$remote_url" == http://* ]]; then
    transport="HTTPS"
  elif [[ "$remote_url" == ssh://* || "$remote_url" == git@* || "$remote_url" == *:* ]]; then
    transport="SSH"
  fi

  echo "🔎 Checking Git push auth (dry-run — nothing pushed)" >&2
  echo "   Remote:    origin" >&2
  echo "   URL:       ${remote_url}" >&2
  echo "   Transport: ${transport}" >&2

  local output
  local status=0
  if [[ "$transport" == "SSH" && -z "${GIT_SSH_COMMAND:-}" ]]; then
    output="$(GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes" \
      git push --dry-run origin "HEAD:refs/heads/__cur8s-auth-check__" 2>&1)" || status=$?
  else
    output="$(GIT_TERMINAL_PROMPT=0 \
      git push --dry-run origin "HEAD:refs/heads/__cur8s-auth-check__" 2>&1)" || status=$?
  fi

  if [[ "$status" -ne 0 ]]; then
    echo "❌ Git push authentication failed for origin" >&2
    echo "   ${output}" >&2
    if [[ "$transport" == "HTTPS" ]]; then
      echo "   Ensure your Git credential helper is configured (for example: gh auth setup-git)" >&2
    elif [[ "$transport" == "SSH" ]]; then
      echo "   Ensure your SSH key is loaded (ssh-add -l) and authorized on the remote" >&2
    fi
    exit 1
  fi

  echo "✅ Git push authentication verified for origin (dry-run — no refs changed)" >&2
}

# Resolve COMPONENT_TAG on origin to its underlying commit SHA (empty if absent).
# Annotated tags (created by release:cut) store a tag-object SHA at
# refs/tags/<tag> and the peeled commit SHA at refs/tags/<tag>^{}; preferring
# the peeled ref lets us compare annotated and lightweight tags alike directly
# against HEAD. Under set -e, network or auth failures abort rather than looking
# like a missing tag.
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

# Preflight for release:cut before running the expensive verify:install cluster test.
# Ensures the target version does not already exist locally or on origin, and
# permits only two starting states:
#   - Clean tree: cutting an already-committed unreleased version (e.g. v0.1.0).
#   - Only mise.toml modified (on a branch, never detached): cutting after a
#     version bump that release:cut will commit only if verify:install passes.
# Any other uncommitted change is rejected so unrelated edits are never silently
# swept into a release commit or tagged unverified.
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

# Preflight for release:publish:git: confirm release:cut already tagged clean
# HEAD locally and that origin does not yet have COMPONENT_TAG, preventing
# accidental tag overwrites or pushing from a different commit.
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

# Preflight for downstream publish tasks (release:publish:oci and
# release:publish:gh): prove the checked-out commit is clean and matches the
# published tag on origin so neither channel can ever ship artifacts for an
# unpushed, modified, or wrong commit (works on both branch and detached-tag
# checkouts).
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

# Push the release commit and tag to origin without ever creating an orphaned
# tag. On a branch, --atomic ensures that if the branch push is rejected (e.g.
# origin moved ahead), the tag is not pushed alone. On a detached HEAD, verify
# the commit is already reachable from an origin branch before pushing the tag.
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

# List all local and origin Git tags merged into one SemVer-ordered table so
# operators can spot local-only, origin-only, or mismatched tags without
# visiting GitHub.
list_tags() {
  require_origin_remote

  local remote_url
  local local_refs
  local remote_refs
  local rows
  remote_url="$(git remote get-url origin)"
  echo "Git tags (${remote_url})"

  local_refs="$(git for-each-ref \
    --format='%(refname:short)%09%(*objectname)%09%(objectname)%09%(creatordate:short)%09%(contents:subject)' \
    refs/tags)"
  remote_refs="$(git ls-remote --tags origin)"

  rows="$(jq -rn --arg local_in "$local_refs" --arg remote_in "$remote_refs" '
    def parse_local:
      ($local_in | split("\n") | map(select(length > 0)) | map(
        split("\t") | {
          key: .[0],
          value: {
            sha: (if (.[1] // "") != "" then .[1] else (.[2] // "") end),
            date: (if (.[3] // "") != "" then .[3] else "-" end),
            subject: (if (.[4] // "") != "" then .[4] else "-" end)
          }
        }
      ) | from_entries);
    def parse_remote:
      reduce ($remote_in | split("\n") | map(select(length > 0))[]) as $line ({};
        ($line | split("\t")) as $parts
        | if ($parts | length) == 2 and ($parts[1] | startswith("refs/tags/")) then
            ($parts[1] | sub("^refs/tags/"; "")) as $raw
            | if ($raw | endswith("^{}")) then
                .[$raw | sub("\\^\\{\\}$"; "")] = {sha: $parts[0], peeled: true}
              elif (.[$raw].peeled // false) then
                .
              else
                .[$raw] = {sha: $parts[0], peeled: false}
              end
          else
            .
          end
      );
    def sort_key($t):
      if ($t | test("^v?[0-9]+\\.[0-9]+\\.[0-9]+$")) then
        ($t | sub("^v"; "") | split(".") | map(tonumber)) as $v
        | [0, -$v[0], -$v[1], -$v[2], $t]
      else
        [1, 0, 0, 0, $t]
      end;
    parse_local as $loc
    | parse_remote as $rem
    | (($loc | keys) + ($rem | keys) | unique | sort_by(sort_key(.))) as $tags
    | if ($tags | length) == 0 then
        empty
      else
        "TAG\tWHERE\tCOMMIT\tDATE\tSUBJECT",
        ($tags[] as $t
          | ($loc[$t] // null) as $l
          | ($rem[$t] // null) as $r
          | (if $l != null and $r != null then
               if $l.sha == $r.sha then "local+origin"
               else "MISMATCH (local:\($l.sha[0:7]) origin:\($r.sha[0:7]))"
               end
             elif $l != null then "local only"
             else "origin only"
             end) as $where
          | (($l.sha // $r.sha // "-")[0:7]) as $commit
          | ($l.date // "-") as $date
          | ($l.subject // "-") as $subject
          | "\($t)\t\($where)\t\($commit)\t\($date)\t\($subject)"
        )
      end
  ')"

  if [[ -z "$rows" ]]; then
    echo "  (none)"
    return 0
  fi

  printf '%s\n' "$rows" | column -t -s $'\t' | sed 's/^/  /'
}

case "$1" in
  validate-semver) validate_semver ;;
  check-auth) check_auth ;;
  require-cut-ready) require_cut_ready ;;
  require-local-tag) require_local_tag ;;
  require-origin-tag) require_origin_tag ;;
  push-tag) push_tag ;;
  list-tags) list_tags ;;
  *) usage ;;
esac
