#!/usr/bin/env bash
# ISKAAR-0111: only releases may be deployed, never develop or any other branch state.
#
# Run this on the server before "docker compose ... up --build". It succeeds only if
#   1. iskaarBE, iskaarFE and Iskaar-deploy are each checked out exactly at a release tag vX.Y.Z,
#   2. all three tags are the same,
#   3. the backend POM <revision> and the frontend package.json version equal that version.
#
# Usage: scripts/check-release.sh [workspace-dir]
#   workspace-dir contains the three repositories (default: parent of Iskaar-deploy).
set -euo pipefail

root="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
be="$root/iskaarBE"
fe="$root/iskaarFE"
dep="$root/Iskaar-deploy"

fail() { echo "NOT A RELEASE: $*" >&2; exit 1; }

tag_of() {
  local repo="$1" tag
  [ -d "$repo/.git" ] || fail "$repo is not a git repository"
  tag="$(git -C "$repo" describe --exact-match --tags HEAD 2>/dev/null || true)"
  [ -n "$tag" ] || fail "$(basename "$repo") is not checked out at a tag (use: git checkout vX.Y.Z)"
  echo "$tag"
}

be_tag="$(tag_of "$be")"
fe_tag="$(tag_of "$fe")"
dep_tag="$(tag_of "$dep")"

[[ "$be_tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "tag '$be_tag' is not a release tag vX.Y.Z"
[ "$be_tag" = "$fe_tag" ] && [ "$be_tag" = "$dep_tag" ] \
  || fail "tags differ: iskaarBE=$be_tag iskaarFE=$fe_tag Iskaar-deploy=$dep_tag"

version="${be_tag#v}"
pom_version="$(sed -n 's:.*<revision>\(.*\)</revision>.*:\1:p' "$be/iskaar/pom.xml" | head -n1)"
fe_version="$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$fe/iskaar-frontend/package.json" | head -n1)"

[ "$pom_version" = "$version" ] || fail "backend POM revision is '$pom_version', expected '$version'"
[ "$fe_version" = "$version" ] || fail "frontend package.json version is '$fe_version', expected '$version'"

echo "OK: release $be_tag (backend, frontend and deployment agree)"
