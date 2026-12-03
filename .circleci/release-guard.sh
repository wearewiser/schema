#!/usr/bin/env bash
# Release guards, run from a checkout of the tagged commit before the manual
# approval. Prints the npm dist-tag for the release on stdout.
#
# Usage: .circleci/release-guard.sh <git-tag>
set -euo pipefail

fail() {
  echo "release-guard: $*" >&2
  exit 1
}

tag="${1:?usage: release-guard.sh <git-tag>}"

# X.Y.Z is a stable release; X.Y.Z-(alpha|beta|rc).N is a prerelease.
pattern='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(alpha|beta|rc)\.(0|[1-9][0-9]*))?$'
[[ "$tag" =~ $pattern ]] ||
  fail "tag '$tag' is not vX.Y.Z or vX.Y.Z-(alpha|beta|rc).N"
version="${tag#v}"
dist_tag="${BASH_REMATCH[5]:-latest}"

name="$(node -p "require('./package.json').name")"
manifest_versions="$(node -p "
  const lock = require('./package-lock.json');
  [require('./package.json').version, lock.version, lock.packages[''].version].join(' ')
")"
[[ "$manifest_versions" == "$version $version $version" ]] ||
  fail "tag '$tag' needs version $version in package.json and package-lock.json, found: $manifest_versions"

# Fetch master now, so the check is against the live branch.
git fetch --quiet --no-tags origin '+refs/heads/master:refs/remotes/origin/master'
git merge-base --is-ancestor HEAD refs/remotes/origin/master ||
  fail "commit $(git rev-parse HEAD) is not on origin/master"

published="$(npm view "$name" versions --json)"
if grep -qF "\"$version\"" <<<"$published"; then
  fail "$name@$version is already published"
fi

echo "release-guard: $name@$version will be published with dist-tag '$dist_tag'" >&2
echo "$dist_tag"
