#!/usr/bin/env bash
# Tests for check-release.sh (ISKAAR-0111) using throw-away git repositories.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

failures=0
expect() { # expect <exit-code> <description> -- uses $tmp as workspace
  local want="$1" desc="$2"
  "$here/check-release.sh" "$tmp" >/dev/null 2>&1
  local got=$?
  if [ "$got" -eq "$want" ]; then echo "PASS: $desc"; else echo "FAIL: $desc (exit $got, wanted $want)"; failures=$((failures+1)); fi
}

mkrepo() { git init -q "$tmp/$1"; }
commit_all() { git -C "$tmp/$1" add -A; git -C "$tmp/$1" commit -q -m "$2"; }

mkrepo iskaarBE; mkdir -p "$tmp/iskaarBE/iskaar"
mkrepo iskaarFE; mkdir -p "$tmp/iskaarFE/iskaar-frontend"
mkrepo Iskaar-deploy
write_versions() { # write_versions <be> <fe>
  printf '<project><properties>\n    <revision>%s</revision>\n</properties></project>\n' "$1" > "$tmp/iskaarBE/iskaar/pom.xml"
  printf '{\n  "name": "iskaar-frontend",\n  "version": "%s"\n}\n' "$2" > "$tmp/iskaarFE/iskaar-frontend/package.json"
  echo x > "$tmp/Iskaar-deploy/f"
}

write_versions 0.9.0-SNAPSHOT 0.9.0-SNAPSHOT
for r in iskaarBE iskaarFE Iskaar-deploy; do commit_all "$r" develop; done
expect 1 "develop (no tag) is rejected"

write_versions 0.9.0 0.9.0
for r in iskaarBE iskaarFE Iskaar-deploy; do commit_all "$r" release; git -C "$tmp/$r" tag v0.9.0; done
expect 1 "release branches unknown (no origin/main, origin/master) are rejected"

# simulate the fetched release branches: the tag commits are on origin/main and origin/master
release_branch() { # release_branch <repo> <branch> <commit>
  git -C "$tmp/$1" update-ref "refs/remotes/origin/$2" "$3"
}
release_branch iskaarBE main v0.9.0
release_branch iskaarFE master v0.9.0
release_branch Iskaar-deploy main v0.9.0
expect 0 "matching tags and versions on the release branches pass"

git -C "$tmp/iskaarFE" tag -d v0.9.0 >/dev/null; git -C "$tmp/iskaarFE" tag v0.8.0
expect 1 "different tags are rejected"
git -C "$tmp/iskaarFE" tag -d v0.8.0 >/dev/null; git -C "$tmp/iskaarFE" tag v0.9.0

write_versions 0.9.0 0.8.0; commit_all iskaarFE wrong; git -C "$tmp/iskaarFE" tag -f v0.9.0 >/dev/null
expect 1 "frontend version differing from the tag is rejected"

write_versions 0.9.0 0.9.0; commit_all iskaarFE fixed; git -C "$tmp/iskaarFE" tag -f v0.9.0 >/dev/null
echo more > "$tmp/iskaarBE/more"; commit_all iskaarBE after-tag
expect 1 "backend commit after the tag (not exactly at the tag) is rejected"

# a tag that is not on the release branch (e.g. set on develop) is rejected
git -C "$tmp/iskaarBE" reset -q --hard v0.9.0
release_branch iskaarFE master v0.9.0
expect 0 "all repos exactly at the release tag on their release branches pass"
git -C "$tmp/iskaarBE" checkout -q -b develop
echo dev > "$tmp/iskaarBE/dev"; commit_all iskaarBE on-develop
git -C "$tmp/iskaarBE" tag -f v0.9.0 >/dev/null
printf '<project><properties>\n    <revision>0.9.0</revision>\n</properties></project>\n' > "$tmp/iskaarBE/iskaar/pom.xml"
commit_all iskaarBE version-on-develop; git -C "$tmp/iskaarBE" tag -f v0.9.0 >/dev/null
expect 1 "backend tag on develop (not on origin/main) is rejected"

[ "$failures" -eq 0 ] && echo "ALL PASSED" || { echo "$failures FAILED"; exit 1; }
