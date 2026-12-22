#!/usr/bin/env bash
# Lists craftcms/docs commits that changed a branch's docset but haven't been pulled into it yet.
#
# Usage: unpulled.sh [<rev>]
#
# <rev> defaults to HEAD, and its docs/.docset names the docset. Pulled commits carry a `Docs-Commit: docs/<docset>@<sha>`
# trailer naming the docset and the craftcms/docs commit they came from, so everything on craftcms/docs main's
# first-parent line after the newest one for this docset that changed docs/<docset>/ is unpulled. Naming the docset
# keeps another docset's pulls, which arrive through merges forward, from counting. Release syncs, which carry a
# `Synced-From:` trailer, came from the source repo, so only changes made on top of them count.
#
# A docset that a release sync created, such as a plugin's, has no `Docs-Commit:` trailer until craftcms/docs first
# changes it, so until then everything after the sync that created it is unpulled.
#
# Prints one `<sha> <subject>` line per unpulled commit, oldest first. Exits with 0 when there are none, 1 when there are
# some, and 2 when <rev> can't have any, such as when craftcms/docs has the docset but <rev> never imported it.
#
# Set DOCS_GIT_DIR to an existing craftcms/docs clone with an up-to-date `main` branch to skip cloning one.
set -euo pipefail

rev=${1:-HEAD}

if [ -z "${DOCS_GIT_DIR:-}" ]; then
    DOCS_GIT_DIR=$(mktemp -d)
    trap 'rm -rf "$DOCS_GIT_DIR"' EXIT
    git clone -q --bare --filter=blob:none --single-branch --branch main https://github.com/craftcms/docs.git "$DOCS_GIT_DIR"
fi
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"

if ! load_docset "$rev"; then
    echo "$rev has no docs/.docset." >&2
    exit 2
fi

trailer="Docs-Commit: docs/$docset@"
base=$(git log -1 --format=%B --grep="^$(re "$trailer")" "$rev" | sed -n "s|^$(re "$trailer")||p" | tail -1)
if [ -z "$base" ]; then
    base=$(docs log --reverse --format=%H --grep="^$(re "Synced-From: $source_repo@$major.")" main -- "docs/$docset")
    base=${base%%$'\n'*}
fi
if [ -z "$base" ]; then
    if docs cat-file -e "main:docs/$docset" 2>/dev/null; then
        echo "$rev has no pulled $docset docs. Import docs/$docset from craftcms/docs first." >&2
        exit 2
    fi
    # The first release sync creates the docset, and there's nothing to pull before it
    exit 0
fi

if ! docs merge-base --is-ancestor "$base" main; then
    echo "craftcms/docs main doesn't contain $base, the last commit $rev pulled." >&2
    exit 2
fi

found=0
for sha in $(docs rev-list --reverse --first-parent "$base..main"); do
    # Compares trees only, so a blobless clone doesn't download any files. See pull_base for release syncs.
    if docs diff-tree -r --quiet "$(pull_base "$sha")" "$sha" -- "docs/$docset"; then
        continue
    fi
    docs log -1 --format='%H %s' "$sha"
    found=1
done
exit $found
