# Releasing @wiser/schema

Releases are published to npm by CircleCI when a tagged `develop` commit is
merged into `release/1` and a person approves the publish. Pushing a tag
publishes nothing. The pipeline is [.circleci/config.yml](.circleci/config.yml).
The TypeDoc site is separate: GitHub Actions deploys it on every push to
`master`, and only then. Nothing in this flow updates `master`, so the site
does not follow `release/1` on its own.

## Branches

| Branch | Receives | Releases |
| --- | --- | --- |
| `feature/*` | commits | nothing |
| `develop` | pull requests from `feature/*` | nothing |
| `release/1` | pull requests from `develop`, as merge commits | `1.x.y` versions |

Changes move in one direction: `feature/*`, then `develop`, then `release/1`.
Nothing is committed on `release/1`, and nothing else is merged into it.

## What the pipeline does

| Trigger | Jobs |
| --- | --- |
| Push to any branch | `verify` |
| Push to `release/1` | `verify`, and `release-check` then `release-build`; then `approve-publish` (manual), then `publish` |
| Push of a tag | none |

- **`verify`** runs on Node 24.22.1: `npm ci`, `npm run lint`, `npm test`,
  `npm run build`, `npm pack`, then
  [.circleci/smoke-test.sh](.circleci/smoke-test.sh), which installs the tarball
  into an empty project and checks that `@wiser/schema` loads and type-checks,
  and `@wiser/schema/zod` too when the checkout has `zod/package.json`. The
  tarball is stored as a build artifact and goes no further. On `release/1`
  this checks the merge commit, as on any other branch.
- **`release-check`** runs [.circleci/release-guard.sh](.circleci/release-guard.sh)
  on the head of `release/1`. The source of the release is the second parent
  of that commit, which is the commit the pull request merged in. The check
  fails unless:
  - the head is a merge commit with exactly two parents;
  - the merge commit has the same files as the source, so the merge added
    nothing of its own;
  - exactly one `v*` tag on GitHub points at the source, read at that moment.
    A tag on an earlier or later commit does not count;
  - that tag is `v1.Y.Z` or `v1.Y.Z-(alpha|beta|rc).N`;
  - `package.json` and `package-lock.json` both carry exactly that version;
  - the source is a commit of `develop` itself, fetched from GitHub at that
    moment. A commit of a branch that was merged into `develop` does not
    count;
  - that version is not on npm yet.
- **`release-build`** runs after `release-check` has passed. It checks out
  the source commit that `release-check` selected, by its SHA, and runs the
  same steps as `verify` there. Its tarball is the only one handed to
  `publish`.
- **`approve-publish`** waits for a person. It only becomes available once
  the three jobs above have passed in the same pipeline.
- **`publish`** publishes the tarball that `release-build` built and tested.
  It does not check out the repository, runs no lifecycle scripts
  (`--ignore-scripts`) and writes nothing to Git. It is the only job that can
  authenticate to npm, with the `NPM_TOKEN` from the shared `publisher`
  context. It fails before publishing if `NPM_TOKEN` is not set. The token
  goes to npm through a private temporary npmrc that holds the literal line
  `//registry.npmjs.org/:_authToken=${NPM_TOKEN}`, which npm expands, and is
  deleted when the step exits. The registry is `https://registry.npmjs.org/`.

So the published tarball is built from a checkout of the tagged commit
itself, not of the merge commit.

The npm dist-tag follows the version:

| Version | dist-tag |
| --- | --- |
| `X.Y.Z` | `latest` |
| `X.Y.Z-alpha.N` | `alpha` |
| `X.Y.Z-beta.N` | `beta` |
| `X.Y.Z-rc.N` | `rc` |

`1.0.0-alpha.0` to `1.0.0-alpha.2` were published by hand without a dist-tag,
so `latest` points at `1.0.0-alpha.2`. Prereleases from this pipeline do not
move `latest`; install them with `npm install @wiser/schema@alpha`. `latest`
moves at the first stable release.

### Merge method

Merge the pull request into `release/1` with **Create a merge commit**. It is
the only method that records the merged commit, as the second parent.

| How `release/1` was updated | Result |
| --- | --- |
| Create a merge commit | released, if the other checks pass |
| Squash and merge, Rebase and merge | refused: the head is not a merge commit |
| Fast-forward push | refused: the head is a `develop` commit, not a merge of one |

Pull requests into `develop` can use any merge method.

### What a refused promotion looks like

CircleCI cannot skip a workflow from inside a job, and the pipeline only runs
after the merge. So a push to `release/1` that is not a valid promotion is not
prevented and is not shown as skipped: `release-check` fails, `release-build`
does not run, the pipeline on `release/1` is red, and `approve-publish` never
becomes available.

## One-time setup

None of this is applied by the repository. An organization admin has to do it
before the first release.

### CircleCI

The release is supported in one setup only: the `github/wearewiser`
organization on CircleCI cloud, with this project on its GitHub OAuth
pipeline. The reason is the shared `publisher` context in step 4: it
belongs to that organization, and its existing restrictions are set there.
A `circleci/<UUID>` organization is a separate organization, which connects
to GitHub through the GitHub App only (see CircleCI's
[VCS integration feature matrix](https://circleci.com/docs/guides/integration/version-control-system-integration-overview/)).

1. In **Organization Settings > Overview**, check that the organization slug
   is `github/wearewiser`. If it is `circleci/<UUID>`, stop. Do not release
   from that organization, and do not create a context there to make it work.
2. Set up the `wearewiser/schema` project in that organization. This creates
   the project's GitHub OAuth pipeline, which reads `.circleci/config.yml`
   from the repository, and its default trigger, which fires on every push,
   branch or tag. Releases run on that pipeline. Do not add a GitHub App
   pipeline or trigger to the project: releases are supported on the GitHub
   OAuth pipeline only, and GitHub App pipelines never build pull requests
   from forks.
3. In **Project Settings > Advanced**:
   - leave **Only build pull requests** off, so that all pushes start a
     pipeline. The release runs on the push that a merge makes to
     `release/1`, and `release/1` has no open pull request at that point.
     With the setting on, CircleCI builds only the default branch, tags and
     branches with an open pull request, so a merge into `release/1` or
     `develop` would start nothing;
   - turn **Build forked pull requests** on and leave **Pass secrets to
     builds from forked pull requests** off. Fork pull requests then get
     `verify` with no contexts, secrets or OIDC tokens.
4. `publish` uses the existing shared `publisher` context in **Organization
   Settings > Contexts**, the context that the publish jobs of other Wiser
   packages already use. Do not create a separate context for this project,
   and do not change `publisher` for it. Before the first release, the owner
   of `publisher` confirms that:
   - this project can use the context under its existing restrictions;
   - its `NPM_TOKEN` can publish `@wiser/schema` directly (see npm below);
   - its existing restrictions, and its other environment variables, which
     `publish` receives too, are acceptable for this project.

   If any of these does not hold, the owner decides what to do. Do not
   replace the context's `NPM_TOKEN`, and do not narrow its restrictions to
   this project, `release/1` or `@wiser/schema`: other projects publish with
   it, and that would break their releases.

   Only `publish` attaches the context, and only on `release/1`; that is this
   repository's config. Who can run a job with the context, and from which
   projects and branches, is decided by the restrictions on `publisher`, not
   by this repository, and nothing in the context limits it to this package.
   Do not put the token in project environment variables.

### npm

`publish` authenticates with the `NPM_TOKEN` that is already in the shared
`publisher` context. The token is shared with the other projects that use
the context, so it is not limited to this package, and this repository does
not create, replace or rotate it.

The token is a bearer credential. Anyone who has it can use it from
anywhere, outside CircleCI and without the `approve-publish` approval, to
publish versions of `@wiser/schema`, and of any other package it can
publish, and to move their dist-tags. The restrictions on the `publisher`
context limit which jobs receive it, not what it can do once copied.

1. The owner of `publisher` confirms that its `NPM_TOKEN` can publish
   `@wiser/schema` directly, without staging and without a two-factor
   prompt: a granular access token with **Read and write (publish and
   stage)** permission on `@wiser/schema`, not stage only, **Bypass
   two-factor authentication** on, and not expired. npm now has only granular
   tokens: legacy (classic) tokens have been removed.

   If the token cannot publish `@wiser/schema`, the owner decides how to
   grant that. Do not replace it with a token for this package only, which
   would break the other projects' releases.
2. In the `@wiser/schema` package settings, check that **Settings >
   Publishing access** allows tokens, that is **Require two-factor
   authentication or a granular access token with bypass 2fa enabled**. With
   **Require two-factor authentication and disallow tokens**, npm refuses
   every granular token, whatever its bypass 2FA setting.

npm has announced that publishing new package versions directly with a
granular access token will be removed in January 2027 (see [Direct
publishing is being deprecated](https://docs.npmjs.com/about-access-tokens/#direct-publishing-is-being-deprecated)).
From then on this `publish` job cannot work with any token, and a new or
rotated token in `publisher` will not bring it back. Plan the move off token
publishing before then, to trusted publishing or to whatever npm then
supports in its place. npm's notice points automation to stage-only tokens
and its staging workflow, in which a maintainer reviews and promotes the
staged version.

Rely on token publishing for as short a time as possible. [npm trusted
publishing](https://docs.npmjs.com/trusted-publishers) over CircleCI OIDC,
which needs no stored token, is the preferred long-term setup. The pipeline
used it until a `publish` failed with `ENEEDAUTH`; why it failed has not been
established. Going back to it is a change to `publish` and to this file, made
and released like any other change. Once it is back, set publishing access to
**Require two-factor authentication and disallow tokens**. That stops every
token, the shared one included, from publishing this package, without
revoking a token that other projects still use.

### GitHub

- `develop`: changes by pull request only, no force pushes, no deletion, and
  the CircleCI `verify` check (`ci/circleci: verify`) required.
- `release/1`: the same, plus:
  - allow only the merge commit method;
  - limit who can merge to the people allowed to release;
  - leave **Require branches to be up to date before merging** off. After the
    first release `release/1` always has merge commits that `develop` lacks,
    and **Update branch** would add a new, untagged commit to `develop`.
- Add two tag rulesets for `v*`, not one. Anyone on a ruleset's bypass list
  bypasses every rule in it, so a single ruleset would let the people who may
  create a tag also move or delete it after `release-check` has read it.
  - Creation: **Restrict creations**, with the people allowed to release on
    the bypass list.
  - Immutability: **Restrict updates** and **Restrict deletions**, with an
    empty bypass list.
- `master` no longer takes part in releases. Keep its existing protection.
  TypeDoc still deploys from `master` only, so the site changes only when
  someone updates `master`.

## Cutting a release

1. Choose the version `V` (without the `v`) and confirm npm does not have it.
   On `release/1` the major version is `1`.

   ```bash
   npm view @wiser/schema versions dist-tags --json
   ```

2. On a `feature/*` branch from the latest `develop`, bump both manifests and
   open a pull request to `develop`:

   ```bash
   npm version "$V" --no-git-tag-version
   git commit -m "$V" package.json package-lock.json
   ```

3. Merge the pull request once `verify` is green. Wait for `verify` to be
   green on the resulting `develop` commit too, then tag that exact commit
   with an annotated tag and push only that tag. The tag push starts no job.

   ```bash
   git fetch origin develop
   git tag -a "v$V" -m "v$V" <develop-sha>
   git push origin "refs/tags/v$V"
   ```

4. Open a pull request from `develop` to `release/1` and merge it with
   **Create a merge commit** while the tagged commit is still the head of
   `develop`. Do not use **Update branch**.

   If `develop` has moved past the tag, open the pull request from a branch
   at the tagged commit instead:

   ```bash
   git push origin "v$V^{commit}:refs/heads/promote/v$V"
   ```

5. Open the `release/1` pipeline in CircleCI. Wait for `verify`,
   `release-check` and `release-build`. The log of `release-build` names the
   commit it built; look at the tarball under its artifacts if you want to.
   Then approve `approve-publish`.

6. Confirm the release on npm:

   ```bash
   npm view "@wiser/schema@$V" version dist.tarball
   npm view @wiser/schema dist-tags
   ```

If a job fails for a reason unrelated to the release, such as a network
error, rerun the workflow from the failed job. If `release-check` fails:

- No tag on the source: push the tag for that commit, then rerun the workflow
  from the failed job.
- Squashed or rebased into `release/1`: open the pull request from `develop`
  again and merge it with **Create a merge commit**.
- The merge commit does not have the same files as its source: `release/1`
  has a change that `develop` lacks. Get that change onto `develop` by pull
  request, tag the new `develop` commit and promote it.
- Anything else: do not move the tag. Fix the cause on `develop` and release
  the next version.

### After a `publish` that failed with an older config

A pipeline runs the config of the commit it was started for, and a rerun
uses the same config. So rerunning a pipeline whose `publish` used OIDC, or
attached the `npm-publish` context, does the same again, even after the
setup above; it does not pick up the `publisher` context or any other change
to `publish`.

Publishing with the `publisher` context needs a new pipeline on `release/1`
whose commit has the revised config. The usual rules still apply:
`release/1` takes the change only from `develop`, through a tagged commit
promoted with a merge commit whose files match it and that passes the
current `release-check`, and a tag is never moved or deleted. The revised
config is not on the commit that an existing tag points at, so it is
released by cutting the next version, as described above, from a `develop`
commit that contains it.

## Moving off the `master` tag pipeline

Until this change, pushing a `v*` tag on a `master` commit started the
release. CircleCI builds a tag with the config at the tagged commit, so that
workflow still exists on every commit that has the old config. Switch over in
this order:

1. Stop the old tag releases. In CircleCI, go through the pipelines of
   `v*` tags:
   - cancel every workflow that is on hold at `approve-publish`;
   - where `approve-publish` has already been approved, the `publish` job is
     already authorized. Let it finish or cancel it, and wait until no
     `publish` job is queued or running. Do not rely on step 2 to stop a job
     that has already started.
2. The old config attaches the `npm-publish` context, not `publisher`. If an
   `npm-publish` context exists, change its expression restriction to
   `pipeline.git.branch == "release/1" and not job.ssh.enabled`. This is the
   switch: from here no tag pipeline can publish. The current `publish` does
   not use `npm-publish`: do not create it if it does not exist, and do not
   add a token to it.

   It does not remove the old approval. A `v*` tag pushed on a commit with
   the old config, or a rerun of an old tag pipeline, still runs the old
   workflow and still offers `approve-publish`. What blocks the release is
   the context, not the approval button: once approved, `publish` fails as
   unauthorized. Expect that failure, and do not loosen the expression to
   clear it.
3. Set up npm as described under [npm](#npm) above.
4. Bring `develop` on GitHub up to `release/1`, keeping its history. When
   this was written `develop` was 49 commits behind `release/1` and had no
   commits of its own, so a fast-forward is enough. Never force-push either
   branch.

   ```bash
   git fetch origin develop release/1
   git rev-list --count origin/release/1..origin/develop   # expect 0
   git push origin origin/release/1:refs/heads/develop     # no --force
   ```

   Git refuses that push unless it is a fast-forward. If `develop` has
   commits of its own, or is already protected, open a pull request from
   `release/1` to `develop` instead and merge it with **Create a merge
   commit**. Do not squash or rebase it: the copies would leave `develop`
   without the `release/1` commits. Either way, finish with:

   ```bash
   git fetch origin develop release/1
   git merge-base --is-ancestor origin/release/1 origin/develop && echo ok
   ```

   A promotion is refused when `release/1` has files that `develop` lacks.
5. Apply the CircleCI and GitHub settings above, then merge this pipeline
   into `develop` by pull request.
6. Cut the first release as described above. The merge brings this pipeline
   to `release/1` with it; do not merge it there on its own, which would only
   produce a red `release-check`.

From then on, do not push `v*` tags on `master` commits. The existing tags
stay where they are: only a tag on the commit being promoted counts.
