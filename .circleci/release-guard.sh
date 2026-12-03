#!/usr/bin/env bash
# Release guards, run from a checkout of the release/<major> head before the
# manual approval. HEAD has to be the merge commit that promoted one tagged
# develop commit. Prints "<version> <dist-tag> <source-sha>" for the release on
# stdout: the source is the commit to build.
#
# Usage: .circleci/release-guard.sh <branch>
set -euo pipefail

fail() {
  echo "release-guard: $*" >&2
  exit 1
}

branch="${1:?usage: release-guard.sh <branch>}"
[[ "$branch" =~ ^release/(0|[1-9][0-9]*)$ ]] ||
  fail "branch '$branch' is not release/<major>"
major="${BASH_REMATCH[1]}"

# The source is the second parent of the merge commit: the commit that was
# merged in. A squash, rebase or fast-forward does not record it.
read -r -a parents <<<"$(git rev-list --parents -n 1 HEAD)"
[[ ${#parents[@]} -eq 3 ]] ||
  fail "commit ${parents[0]} is not a two-parent merge commit; promote with 'Create a merge commit'"
head="${parents[0]}"
source="${parents[2]}"

[[ "$(git rev-parse "$head^{tree}")" == "$(git rev-parse "$source^{tree}")" ]] ||
  fail "merge commit $head does not have the same files as its source $source"

# Version tags on the source, read from GitHub now. Only a tag that points at
# the source itself counts, never one found elsewhere in its history. An
# annotated tag is listed twice, the second time with the commit it points at.
source_tags="$(git ls-remote --tags origin 'refs/tags/v*' |
  awk -v sha="$source" '$1 == sha { sub("^refs/tags/", "", $2); sub(/\^\{\}$/, "", $2); print $2 }')"
[[ -n "$source_tags" ]] ||
  fail "no v* tag points at source $source"
[[ "$(wc -l <<<"$source_tags")" -eq 1 ]] ||
  fail "more than one v* tag points at source $source: $(tr '\n' ' ' <<<"$source_tags")"
tag="$source_tags"

# X.Y.Z is a stable release; X.Y.Z-(alpha|beta|rc).N is a prerelease.
pattern='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(alpha|beta|rc)\.(0|[1-9][0-9]*))?$'
[[ "$tag" =~ $pattern ]] ||
  fail "tag '$tag' is not vX.Y.Z or vX.Y.Z-(alpha|beta|rc).N"
[[ "${BASH_REMATCH[1]}" == "$major" ]] ||
  fail "tag '$tag' is not a $major.x.y version, which is all $branch releases"
version="${tag#v}"
dist_tag="${BASH_REMATCH[5]:-latest}"

name="$(node -p "require('./package.json').name")"
manifest_versions="$(node -p "
  const lock = require('./package-lock.json');
  [require('./package.json').version, lock.version, lock.packages[''].version].join(' ')
")"
[[ "$manifest_versions" == "$version $version $version" ]] ||
  fail "tag '$tag' needs version $version in package.json and package-lock.json, found: $manifest_versions"

# Fetch develop now, so the check is against the live branch. Its first-parent
# history is the commits that have been its head, which leaves out the commits
# of the branches merged into it.
git fetch --quiet --no-tags origin '+refs/heads/develop:refs/remotes/origin/develop'
grep -qxF "$source" <<<"$(git rev-list --first-parent refs/remotes/origin/develop)" ||
  fail "source $source is not a commit of origin/develop"

published="$(npm view "$name" versions --json)"
if grep -qF "\"$version\"" <<<"$published"; then
  fail "$name@$version is already published"
fi

echo "release-guard: $name@$version from $source will be published with dist-tag '$dist_tag'" >&2
echo "$version $dist_tag $source"
