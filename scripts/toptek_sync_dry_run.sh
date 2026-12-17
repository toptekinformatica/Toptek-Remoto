#!/usr/bin/env bash
# Dry-run merge only. No push, no signing, no publication.
set -euo pipefail
tag="${1:?upstream tag required}"
[[ "$tag" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
git fetch --no-tags https://github.com/rustdesk/rustdesk.git "refs/tags/$tag"
upstream=$(git rev-parse 'FETCH_HEAD^{commit}')
git config user.name 'Toptek Sync Test'
git config user.email 'sync-test@users.noreply.github.com'
for branch in toptek-r3.4-dev toptek-agenda-r4.5-dev; do
  git fetch --no-tags origin "refs/heads/$branch"
  base=$(git rev-parse FETCH_HEAD)
  git checkout --detach "$base"
  git merge-base "$base" "$upstream" >/dev/null || { echo "No common history: $branch"; exit 1; }
  if ! git merge --no-commit --no-ff "$upstream"; then
    mapfile -t conflicts < <(git diff --name-only --diff-filter=U)
    if (( ${#conflicts[@]} == 0 )); then
      git merge --abort || true
      exit 1
    fi
    for file in "${conflicts[@]}"; do
      case "$file" in
        flutter/windows/runner/resources/app_icon.ico|res/icon.ico)
          git checkout --ours -- "$file"
          git add -- "$file"
          echo "Preserved Toptek icon: $file"
          ;;
        *)
          echo "STOP: unapproved conflict in $branch: $file"
          git merge --abort || true
          exit 1
          ;;
      esac
    done
    test -z "$(git diff --name-only --diff-filter=U)"
  fi
  git diff --cached --stat
  git merge --abort 2>/dev/null || true
  echo "Merge simulation passed: $branch ($base) upstream $upstream"
done
