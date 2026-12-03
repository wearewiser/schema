# Releasing @wiser/schema

Releases are published to npm by CircleCI when a version tag is pushed and a
person approves the publish. The pipeline is [.circleci/config.yml](.circleci/config.yml).
The TypeDoc site is separate: GitHub Actions deploys it on every push to
`master`.

## What the pipeline does

| Trigger | Jobs |
| --- | --- |
| Push to any branch | `verify` |
| Push of a tag starting with `v` | `verify` and `release-check`, then `approve-publish` (manual), then `publish` |

- **`verify`** runs on Node 24.22.1: `npm ci`, `npm run lint`, `npm test`,
  `npm run build`, `npm pack`, then
  [.circleci/smoke-test.sh](.circleci/smoke-test.sh), which installs the tarball
  into an empty project and checks that it loads and type-checks. The tarball
  is stored as a build artifact.
- **`release-check`** runs [.circleci/release-guard.sh](.circleci/release-guard.sh).
  It fails unless:
  - the tag is `vX.Y.Z` or `vX.Y.Z-(alpha|beta|rc).N`;
  - `package.json` and `package-lock.json` both carry exactly that version;
  - the tagged commit is on `master`, fetched from GitHub at that moment;
  - that version is not on npm yet.
- **`approve-publish`** waits for a person. It only becomes available once
  both jobs above have passed.
- **`publish`** publishes the tarball that `verify` built and tested. It does
  not check out the repository, runs no lifecycle scripts (`--ignore-scripts`)
  and writes nothing to Git. It is the only job that can authenticate to npm.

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

## One-time setup

None of this is applied by the repository. An organization admin has to do it
before the first release.

### CircleCI

1. Set up the `wearewiser/schema` project in CircleCI cloud, using the config
   in the repository. Check that tag pushes start a pipeline: a GitHub App
   pipeline needs a trigger that includes tag pushes.
2. In **Project Settings > Advanced**, leave **Pass secrets to builds from
   forked pull requests** off.
3. In **Organization Settings > Contexts**, create a context named
   `npm-publish`. It holds no environment variables. Restrict it:
   - remove `All members` and add the security group allowed to release;
   - add a project restriction for this project;
   - add the expression restriction
     `pipeline.git.tag starts-with "v" and not job.ssh.enabled`.

   Only `publish` uses the context. A person outside the security group can
   click approve, but `publish` then fails as unauthorized.

### npm

Publishing uses [npm trusted publishing](https://docs.npmjs.com/trusted-publishers)
over CircleCI OIDC, so there is no npm token to store. It needs CircleCI
cloud, npm 11.5.1 or later and Node 22.14.0 or later; the pinned image
satisfies both. npm does not generate provenance attestations for CircleCI.

1. On npmjs.com, open the `@wiser/schema` package settings and add a CircleCI
   trusted publisher with:
   - the CircleCI organization ID, project ID and pipeline definition ID;
   - VCS origin `github.com/wearewiser/schema`;
   - the context ID of `npm-publish`;
   - `npm publish` allowed.

   The same from the CLI (npm 11.15.0 or later, account 2FA on):

   ```bash
   npm trust circleci @wiser/schema \
     --org-id <uuid> --project-id <uuid> --pipeline-definition-id <uuid> \
     --vcs-origin github.com/wearewiser/schema \
     --context-id <npm-publish-context-uuid> --allow-publish
   ```

2. After the first release through the pipeline, set **Settings > Publishing
   access** to **Require two-factor authentication and disallow tokens**, and
   revoke any automation tokens that can publish this package.

### GitHub

- Keep `master` protected: changes by pull request only, no force pushes.
- Add a tag ruleset for `v*` that limits creating, updating and deleting those
  tags to the people allowed to release.

## Cutting a release

1. Choose the version `V` (without the `v`) and confirm npm does not have it:

   ```bash
   npm view @wiser/schema versions dist-tags --json
   ```

2. On a branch from the latest `master`, bump both manifests and open a pull
   request to `master`:

   ```bash
   npm version "$V" --no-git-tag-version
   git commit -m "$V" package.json package-lock.json
   ```

3. When `verify` is green and the pull request is merged, tag the merged
   commit with an annotated tag and push only that tag:

   ```bash
   git fetch origin master
   git tag -a "v$V" -m "v$V" <merged-sha>
   git push origin "refs/tags/v$V"
   ```

   The tagged commit has to contain `.circleci/config.yml`.

4. Open the tag's pipeline in CircleCI. Wait for `verify` and `release-check`,
   look at the tarball under the `verify` artifacts if you want to, then
   approve `approve-publish`.

5. Confirm the release on npm:

   ```bash
   npm view "@wiser/schema@$V" version dist.tarball
   npm view @wiser/schema dist-tags
   ```

If a job fails for a reason unrelated to the release, such as a network
error, rerun the workflow from the failed job. If a guard fails, do not move
the tag: fix the cause on `master` and release the next version.
