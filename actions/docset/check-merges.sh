#!/usr/bin/env bash
# Fails when a merge in <range> brought another docset's docs/ changes into a branch. Each branch keeps only the docset
# its docs/.docset names, so a merge between branches with different docsets, such as 5.13 into 6.x, restores docs/
# before committing:
#
#   git merge --no-commit 5.13
#   git restore --source=HEAD --staged --worktree -- docs
#   git commit --no-edit
#
# Usage: check-merges.sh <range>, such as origin/6.x..HEAD
set -euo pipefail

range=${1:?usage: check-merges.sh <range>}

docset_at() { { git show "$1:docs/.docset" 2>/dev/null || true; } | tr -d '[:space:]'; }

failed=0
for merge in $(git rev-list --merges "$range"); do
    target=$(docset_at "$merge^1")
    for parent in $(git rev-list --no-walk --parents "$merge" | cut -d' ' -f3-); do
        source=$(docset_at "$parent")
        if [ -n "$target" ] && [ -n "$source" ] && [ "$source" != "$target" ] &&
            ! git diff --quiet "$merge^1" "$merge" -- docs; then
            echo "$(git log -1 --format='%h %s' "$merge") changed docs/ with $source docs. Restore docs/ from the $target side." >&2
            failed=1
        fi
    done
done
exit $failed
