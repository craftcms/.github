#!/usr/bin/env bash
# Copies a release's docs/ folder over its docset in craftcms/docs, which docs/.docset names, when the release belongs
# to the branch docsets.json assigns the docset, has its major's best stability so far, and is the newest release at
# that stability. Run from a checkout of the tag.
#
# Usage: DOCS_GIT_DIR=<craftcms/docs checkout of main> sync.sh <tag>
#
# The copy is pushed straight to craftcms/docs main. When craftcms/docs has docset changes the tag never pulled, such as
# a fix merged while the release was being tagged, it goes to a sync/<docset> pull request instead, since copying
# would undo them.
set -euo pipefail

tag=${1:?usage: sync.sh <tag>}
script_dir=$(dirname "$0")
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$script_dir/lib.sh"

if [ "$(git rev-parse HEAD)" != "$(git rev-parse "$tag^{commit}")" ]; then
    echo "Check out $tag before syncing its docs." >&2
    exit 2
fi
if ! load_docset "$tag"; then
    echo "$tag has no docs/.docset, so it has no docs to sync."
    exit 0
fi
if [ "$source_repo" != "${GITHUB_REPOSITORY:-$source_repo}" ]; then
    echo "docsets.json in craftcms/docs syncs the $docset docset from $source_repo, not $GITHUB_REPOSITORY." >&2
    exit 2
fi
if [ "${tag%%.*}" != "$major" ]; then
    echo "$tag doesn't sync: the $docset docset follows $source_repo's $source_branch branch."
    exit 0
fi

tags=$(git ls-remote --tags --refs origin "refs/tags/$major.*")
set +e
php "$script_dir/release-qualifies.php" "$tag" <<<"$tags"
status=$?
set -e
if [ "$status" = 1 ]; then
    exit 0
elif [ "$status" != 0 ]; then
    exit "$status"
fi

set +e
unpulled=$("$script_dir/unpulled.sh" "$tag")
status=$?
set -e
if [ "$status" -gt 1 ]; then
    exit "$status"
fi

# An open pull request may hold a person's work on an earlier sync, and merging it after this sync would publish older
# docs, so every later sync waits until it's merged or closed
pr_branch="sync/$docset"
open_pr=$(gh pr list -R craftcms/docs --head "$pr_branch" --state open --json number -q '.[].number')
if [ -n "$open_pr" ]; then
    echo "craftcms/docs#$open_pr holds an earlier $docset sync. Merge or close it, then sync $tag again: gh workflow run docs.yml --ref $tag" >&2
    exit 1
fi

case "$tag" in
    *-alpha*) stability=alpha ;;
    *-beta*) stability=beta ;;
    *-RC* | *-rc*) stability=rc ;;
    *) stability=stable ;;
esac

source_commit=$(git rev-parse HEAD)
target="$DOCS_GIT_DIR/docs/$docset"
rm -rf "$target"
mkdir -p "$(dirname "$target")"
cp -R docs "$target"
rm "$target/.docset"

releases="$DOCS_GIT_DIR/docs/.vuepress/sets/docset-releases.json"
[ -f "$releases" ] || echo '{}' >"$releases"
jq --indent 2 --arg key "$docset" --arg tag "$tag" --arg stability "$stability" \
    '.[$key] = {tag: $tag, stability: $stability}' "$releases" >"$releases.tmp"
mv "$releases.tmp" "$releases"

cd "$DOCS_GIT_DIR"
git add -A "docs/$docset" "$releases"
if git diff --cached --quiet; then
    echo "craftcms/docs already has the $tag docs."
    exit 0
fi
git commit -q -m "Sync $docset docs from $source_repo $tag" \
    --trailer "Synced-From: $source_repo@$tag" --trailer "Synced-Commit: $source_commit"

if [ "$status" = 0 ]; then
    git push -q origin HEAD:main
    echo "Synced the $tag docs to craftcms/docs."
    exit 0
fi

git push -q -f origin "HEAD:refs/heads/$pr_branch"
gh pr create -R craftcms/docs --base main --head "$pr_branch" \
    --title "Sync $docset docs from $source_repo $tag" \
    --body "Copying the $tag docs would undo these craftcms/docs changes, which $tag doesn't have:

$(sed 's/^/- /' <<<"$unpulled")

They'll reach $source_repo with its next docs pull and ship with the next release. Merge this to publish $tag's docs now and restore those changes afterward, or close it and let the next release sync."
echo "$tag lacks craftcms/docs changes, so its docs went to a pull request." >&2
exit 1
