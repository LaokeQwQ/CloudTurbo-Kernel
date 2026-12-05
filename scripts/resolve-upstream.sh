#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C

source_name="${1:-xanmod}"
requested_ref="${2:-auto}"

validate_ref() {
  local ref="$1"
  if [[ "$ref" == "auto" ]]; then
    return 0
  fi
  if [[ -z "$ref" ]] ||
     [[ "$ref" == *$'\n'* ]] ||
     [[ "$ref" == *$'\r'* ]] ||
     [[ "$ref" == -* ]] ||
     [[ "$ref" == /* ]] ||
     [[ "$ref" == */ ]] ||
     [[ "$ref" == *"//"* ]] ||
     [[ "$ref" == *".."* ]] ||
     [[ "$ref" == "." ]] ||
     [[ "$ref" == "./"* ]] ||
     [[ "$ref" == *"/./"* ]] ||
     [[ "$ref" == *"/." ]] ||
     [[ ! "$ref" =~ ^[A-Za-z0-9._/-]+$ ]]; then
    echo "invalid ref: $ref" >&2
    return 1
  fi
}

if ! validate_ref "$requested_ref"; then
  exit 2
fi

case "$source_name" in
  xanmod)
    repo="https://gitlab.com/xanmod/linux.git"
    ;;
  debian)
    echo "unsupported source: debian is not currently supported because salsa.debian.org/kernel-team/linux.git is packaging-only (upstream kernel source + quilt patch extraction is not yet implemented)" >&2
    exit 2
    ;;
  *)
    echo "unsupported source: $source_name" >&2
    exit 2
    ;;
esac

git_ls_remote() {
  local attempt=1
  local max_attempts=5
  local delay=2
  local out
  while true; do
    if out="$(GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=30 git ls-remote "$@")"; then
      if [[ -n "$out" ]]; then
        printf '%s\n' "$out"
      fi
      return 0
    fi
    if (( attempt >= max_attempts )); then
      echo "git ls-remote failed after ${max_attempts} attempts: $*" >&2
      return 1
    fi
    echo "git ls-remote attempt ${attempt}/${max_attempts} failed; retrying in ${delay}s..." >&2
    sleep "$delay"
    attempt=$((attempt + 1))
    delay=$((delay * 2))
  done
}

resolve_tag_sha() {
  local tag_name="$1"
  local tags_out
  tags_out="$(git_ls_remote --tags "$repo" "refs/tags/$tag_name" "refs/tags/${tag_name}^{}")"
  printf '%s\n' "$tags_out" \
    | awk -v tag="refs/tags/$tag_name" -v peeled="refs/tags/${tag_name}^{}" '
        $2 == tag    { tag_sha = $1 }
        $2 == peeled { peeled_sha = $1 }
        END {
          if (peeled_sha != "") print peeled_sha
          else if (tag_sha != "") print tag_sha
        }
      '
}

resolve_head_sha() {
  local branch_name="$1"
  local heads_out
  heads_out="$(git_ls_remote --heads "$repo" "refs/heads/$branch_name")"
  printf '%s\n' "$heads_out" \
    | awk -v ref="refs/heads/$branch_name" '$2 == ref { sha = $1 } END { print sha }'
}

resolved_ref=""
sha=""

if [[ "$requested_ref" == "auto" ]]; then
  heads_out="$(git_ls_remote --heads "$repo")"
  latest_line="$(
    printf '%s\n' "$heads_out" \
      | awk '$2 ~ /^refs\/heads\/[0-9]+(\.[0-9]+)+$/ {
          ref = $2
          sub(/^refs\/heads\//, "", ref)
          print ref "\t" $1
        }' \
      | sort -t $'\t' -k1,1V \
      | tail -n 1
  )"
  if [[ -z "$latest_line" ]]; then
    echo "unable to resolve upstream ref for $source_name" >&2
    exit 3
  fi
  IFS=$'\t' read -r resolved_ref sha <<< "$latest_line"
elif [[ "$requested_ref" =~ ^[0-9a-fA-F]{40}$ ]]; then
  resolved_ref="$requested_ref"
  sha="${requested_ref,,}"
elif [[ "$requested_ref" == refs/tags/* ]]; then
  resolved_ref="${requested_ref#refs/tags/}"
  sha="$(resolve_tag_sha "$resolved_ref")"
elif [[ "$requested_ref" == refs/heads/* ]]; then
  resolved_ref="${requested_ref#refs/heads/}"
  sha="$(resolve_head_sha "$resolved_ref")"
else
  resolved_ref="$requested_ref"
  sha="$(resolve_head_sha "$resolved_ref")"
  if [[ -z "$sha" ]]; then
    sha="$(resolve_tag_sha "$resolved_ref")"
  fi
fi

if [[ -z "$resolved_ref" ]]; then
  echo "unable to resolve upstream ref for $source_name" >&2
  exit 3
fi

sha="${sha,,}"
if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "unable to resolve sha for $repo $resolved_ref" >&2
  exit 4
fi

printf '%s=%q\n' \
  SOURCE_NAME "$source_name" \
  SOURCE_REPO "$repo" \
  REQUESTED_REF "$requested_ref" \
  RESOLVED_REF "$resolved_ref" \
  RESOLVED_SHA "$sha"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    printf 'source_name=%s\n' "$source_name"
    printf 'source_repo=%s\n' "$repo"
    printf 'requested_ref=%s\n' "$requested_ref"
    printf 'resolved_ref=%s\n' "$resolved_ref"
    printf 'resolved_sha=%s\n' "$sha"
  } >> "$GITHUB_OUTPUT"
fi
