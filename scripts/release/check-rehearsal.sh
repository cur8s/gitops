#!/usr/bin/env bash
# Validate the release rehearsal checkout and read the previous published artifact.
# Run by the release workflow after fetching the repository's tags.
# Usage: scripts/release/check-rehearsal.sh <full-git-ref> <dry_run>
# Prints the verified upgrade baseline commit when a previous release exists.
set -euo pipefail
: "${COMPONENT_TAG:?must be set (mise.toml [env]); run through mise}"
: "${COMPONENT_NAME:?must be set (mise.toml [env]); run through mise}"
: "${CUR8S_REGISTRY:?must be set (mise.toml [env]); run through mise}"

if [[ $# -ne 2 || ( "$2" != true && "$2" != false ) ]]; then
  echo "usage: $0 <full-git-ref> <true|false>" >&2
  exit 1
fi

release_ref="$1"
dry_run="$2"
scripts/release/git.sh validate-semver

allow_current_version=false
if [[ "$release_ref" == refs/tags/* ]]; then
  if [[ "$release_ref" != "refs/tags/${COMPONENT_TAG}" ]]; then
    printf 'Release ref %s must match refs/tags/%s.\n' "$release_ref" "$COMPONENT_TAG" >&2
    exit 1
  fi
  scripts/release/git.sh require-origin-tag >&2
elif [[ "$release_ref" == refs/heads/* && "$dry_run" == true ]]; then
  # Development can continue under the last published version until the next version bump.
  allow_current_version=true
else
  printf 'A publish run requires refs/tags/%s. Branches are accepted for dry runs.\n' "$COMPONENT_TAG" >&2
  exit 1
fi

if [[ "$dry_run" != true ]]; then
  echo 'Set dry_run to true to run the read-only rehearsal.' >&2
  exit 1
fi

candidate_sha="$(git rev-parse --verify 'HEAD^{commit}')"
printf 'Rehearsing %s from %s (%s).\n' "$COMPONENT_TAG" "$release_ref" "$candidate_sha" >&2

baseline_tag="$(gh api --paginate --slurp 'repos/{owner}/{repo}/releases?per_page=100' | jq -r \
  --arg candidate "$COMPONENT_TAG" --argjson allow_current "$allow_current_version" '
    def stable: test("^v(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)$");
    def version_key: ltrimstr("v") | split(".") | map([length, .]);
    ($candidate | version_key) as $target
    | [ .[][]
        | select(.draft == false and .prerelease == false)
        | .tag_name
        | select(stable)
        | select((version_key < $target) or ($allow_current and . == $candidate)) ]
    | max_by(version_key) // empty
  ')"

baseline_pin="${UPGRADE_BASELINE_REF:-}"
if [[ -z "$baseline_tag" ]]; then
  if [[ -n "$baseline_pin" ]]; then
    echo 'The configured baseline requires an eligible published stable release.' >&2
    exit 1
  fi
  echo 'GitHub release metadata is readable. No eligible published release exists for the upgrade or GHCR check.' >&2
  exit 0
fi

if ! baseline_sha="$(git rev-parse --verify --quiet "refs/tags/${baseline_tag}^{commit}")"; then
  printf 'Published stable release %s does not resolve to a fetched Git tag.\n' "$baseline_tag" >&2
  exit 1
fi
if [[ "$baseline_pin" != "$baseline_sha" || "$candidate_sha" == "$baseline_sha" ]]; then
  printf 'UPGRADE_BASELINE_REF must pin published %s (%s) at a different commit from the candidate.\n' \
    "$baseline_tag" "$baseline_sha" >&2
  exit 1
fi
printf 'GitHub release metadata is readable. Verified pinned baseline %s (%s).\n' "$baseline_tag" "$baseline_sha" >&2

oci_repository="${CUR8S_REGISTRY}/${COMPONENT_NAME}"
baseline_digest="$(oras resolve "${oci_repository}:${baseline_tag}")"
oras manifest fetch "${oci_repository}@${baseline_digest}" >/dev/null
printf 'Read published OCI manifest %s:%s@%s.\n' "$oci_repository" "$baseline_tag" "$baseline_digest" >&2
printf '%s\n' "$baseline_sha"
