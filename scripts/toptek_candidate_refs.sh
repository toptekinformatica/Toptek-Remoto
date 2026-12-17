#!/usr/bin/env bash
# Prepare immutable candidate refs. Run only in trusted workflow with explicit write permission.
set -euo pipefail
dir="${1:?candidate directory}"
tag="${2:?upstream tag}"
[[ "$tag" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
while read -r base_branch base upstream candidate; do
  case "$base_branch" in
    toptek-r3.4-dev|toptek-agenda-r4.5-dev) ;;
    *) exit 2 ;;
  esac
  for sha in "$base" "$upstream" "$candidate"; do [[ "$sha" =~ ^[a-f0-9]{40}$ ]] || exit 2; done
  git fetch "$dir/$base_branch.bundle" HEAD
  test "$(git rev-parse FETCH_HEAD)" = "$candidate"
  git merge-base --is-ancestor "$base" "$candidate"
  git merge-base --is-ancestor "$upstream" "$candidate"
  ref="toptek-candidate/$base_branch/$tag-${base:0:12}-${upstream:0:12}"
  printf '%s %s\n' "$ref" "$candidate"
done < "$dir/candidates.txt"
