# shellcheck shell=bash
# Sourced by the docset scripts. DOCS_GIT_DIR is a craftcms/docs clone with an up-to-date main branch.

DOCS_GIT_DIR=$(cd "${DOCS_GIT_DIR:?Set DOCS_GIT_DIR to a craftcms/docs clone.}" && pwd)
docs() { git -C "$DOCS_GIT_DIR" "$@"; }

# Escapes a string for use in a `git --grep` or sed pattern
re() { sed 's/[][\.*^$]/\\&/g' <<<"$1"; }

# Sets docset from <rev>'s docs/.docset, such as `cloud` or `commerce/5.x`, and source_repo, source_branch, and major
# from that docset's entry in craftcms/docs' docsets.json. Returns 1 when <rev> has no docs/.docset, and exits with 2
# when docsets.json has no entry for it.
load_docset() {
    docset=$({ git show "$1:docs/.docset" 2>/dev/null || true; } | tr -d '[:space:]')
    [ -n "$docset" ] || return 1
    local entry
    entry=$(docs show main:docsets.json | jq -c --arg docset "$docset" '.[$docset] // empty')
    if [ -z "$entry" ]; then
        echo "docsets.json in craftcms/docs has no $docset docset." >&2
        exit 2
    fi
    source_repo=$(jq -r .repo <<<"$entry")
    source_branch=$(jq -r .branch <<<"$entry")
    major=${source_branch%%.*}
}

# The commit a craftcms/docs commit's changes get pulled from. A release sync came from the source repo, so a merge with
# one, such as a sync pull request, only adds what came after it, such as commits a person added to the pull request.
# A sync pushed straight to main adds nothing.
pull_base() {
    local sync
    sync=$(docs log -1 --format=%H --grep="^$(re "Synced-From: $source_repo@$major.")" "$1^1..$1")
    echo "${sync:-$1^1}"
}
