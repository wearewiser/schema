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
  authenticate to npm, with the `NPM_TOKEN` from the `npm-publish` context.
  It fails before publishing if `NPM_TOKEN` is not set. The token goes to npm
  through a private temporary npmrc that holds the literal line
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
pipeline. The reason is the security group restriction in step 4, which
limits who can release. CircleCI's
[VCS integration feature matrix](https://circleci.com/docs/guides/integration/version-control-system-integration-overview/)
offers it in `github` type organizations and not in `circleci/<UUID>`
organizations, which connect to GitHub through the GitHub App only.

1. In **Organization Settings > Overview**, check that the organization slug
   is `github/wearewiser`. If it is `circleci/<UUID>`, stop. Do not release
   from that organization, and do not drop the security group restriction to
   make it work there.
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
4. In **Organization Settings > Contexts**, create a context named
   `npm-publish`. It holds one environment variable, `NPM_TOKEN` (see npm
   below), and nothing else. Restrict it:
   - remove `All members` and add the security group allowed to release;
   - add a project restriction for this project;
   - add the expression restriction
     `pipeline.git.branch == "release/1" and not job.ssh.enabled`.

   Only `publish` uses the context. A person outside the security group can
   click approve, but `publish` then fails as unauthorized. The expression
   keeps the context, and so the token, away from every tag pipeline and
   every other branch, whatever the config at that commit says. Do not put
   the token in any other context, such as one shared across the
   organization, or in project environment variables.

### npm

`publish` authenticates with an npm access token. Use a token made for this
package and for this purpose only, not a broader token shared with other
projects.

The token is a bearer credential. Anyone who has it can use it from
anywhere, outside CircleCI and without the `approve-publish` approval, to
publish versions of `@wiser/schema` and to move its dist-tags. The
restrictions on the `npm-publish` context limit which jobs receive it, not
what it can do once copied.

1. On npmjs.com, as a maintainer of `@wiser/schema`, create a granular access
   token with:
   - under **Packages and scopes**, permission **Read and write (publish and
     stage)**, not stage only, and **Only select packages and scopes** with
     only the `@wiser/schema` package;
   - under **Organizations**, permission **No access**. This is a separate
     setting from the package selection above, so set it explicitly;
   - **Bypass two-factor authentication** on. It is off by default, and
     without it the token cannot publish non-interactively;
   - the shortest expiry that covers the release you need it for.

   npm now has only granular tokens: legacy (classic) tokens have been
   removed.
2. In the `npm-publish` context, add it as the environment variable
   `NPM_TOKEN`. Paste it there only: do not store it anywhere else, and do
   not add it to any other context.
3. In the `@wiser/schema` package settings, check that **Settings >
   Publishing access** allows tokens, that is **Require two-factor
   authentication or a granular access token with bypass 2fa enabled**. With
   **Require two-factor authentication and disallow tokens**, npm refuses
   every granular token, whatever its bypass 2FA setting.
4. When the token is no longer needed, delete `NPM_TOKEN` from the context
   and revoke the token on npmjs.com. Do not wait for it to expire.

npm has announced that publishing new package versions directly with a
granular access token will be removed in January 2027 (see [Direct
publishing is being deprecated](https://docs.npmjs.com/about-access-tokens/#direct-publishing-is-being-deprecated)).
From then on this `publish` job cannot work with any token, and creating or
rotating a token will not bring it back. Plan the move off token publishing
before then, to trusted publishing or to whatever npm then supports in its
place. npm's notice points automation to stage-only tokens and its staging
workflow, in which a maintainer reviews and promotes the staged version.

Use the token for as short a time as possible. [npm trusted
publishing](https://docs.npmjs.com/trusted-publishers) over CircleCI OIDC,
which needs no stored token, is the preferred long-term setup. The pipeline
used it until a `publish` failed with `ENEEDAUTH`; why it failed has not been
established. Going back to it is a change to `publish` and to this file, made
and released like any other change. Once it is back, set publishing access to
**Require two-factor authentication and disallow tokens** and revoke every
token that can publish this package.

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

### After a `publish` that failed with OIDC

A pipeline runs the config of the commit it was started for, and a rerun
uses the same config. So rerunning a pipeline whose `publish` used OIDC runs
OIDC again, even after the npm setup above; it does not pick up this change
to `publish`.

Publishing with the token needs a new pipeline on `release/1` whose commit
has the revised config. The usual rules still apply: `release/1` takes the
change only from `develop`, through a tagged commit promoted with a merge
commit whose files match it, and a tag is never moved or deleted. The
revised config is not on the commit that an existing tag points at, so it is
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
2. Change the expression restriction on the `npm-publish` context to
   `pipeline.git.branch == "release/1" and not job.ssh.enabled`. This is the
   switch: from here no tag pipeline can publish.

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
