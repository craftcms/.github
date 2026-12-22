#!/usr/bin/env bash
# Previews a repository's docs/ inside craftcms/docs, which holds the theme and the other docsets, at
# http://localhost:8080/docs/. Run from anywhere in the repository; docs/.docset names the docset it replaces.
#
# Usage: preview.sh [dev|build]
#
# `dev` (the default) runs the VuePress dev server with docs/ linked in as docs/<docset>/, so edits show up as you save.
# `build` copies docs/ in and runs craftcms/docs' textlint and production build, the way CI checks pull requests.
#
# craftcms/docs is cloned into .docs-preview/, and updated on each run. It runs VuePress 1, which needs Node 16.
# Set DOCS_REF to preview against a craftcms/docs branch other than main.
set -euo pipefail

mode=${1:-dev}
cd "$(git rev-parse --show-toplevel)"
root=$PWD
docset=$(tr -d '[:space:]' <docs/.docset)
ref=${DOCS_REF:-main}
clone=.docs-preview

if [ ! -d "$clone/.git" ]; then
    git clone -q --filter=blob:none https://github.com/craftcms/docs.git "$clone"
fi
git -C "$clone" fetch -q origin "$ref"
git -C "$clone" checkout -q -f FETCH_HEAD
git -C "$clone" clean -q -fdx -e node_modules

rm -rf "${clone:?}/docs/$docset"
mkdir -p "$(dirname "$clone/docs/$docset")"
if [ "$mode" = build ]; then
    cp -R docs "$clone/docs/$docset"
else
    ln -s "$root/docs" "$clone/docs/$docset"
fi

cd "$clone"
# browserslist would otherwise find the repository's own config in a folder above the clone
export BROWSERSLIST=defaults
npm ci --no-audit --no-fund --loglevel=error
case "$mode" in
    dev) npm run docs:dev ;;
    build) npx textlint "docs/$docset/**" && npm run docs:build ;;
    *) echo "usage: preview.sh [dev|build]" >&2 && exit 2 ;;
esac
