#!/usr/bin/env bash
# Installs a packed tarball into an empty project, then checks that the
# package loads and that its type declarations compile. Run `npm ci` first:
# the type check uses this repository's TypeScript.
#
# Usage: .circleci/smoke-test.sh <tarball>
set -euo pipefail

[[ $# -eq 1 && -f "$1" ]] || {
  echo "usage: smoke-test.sh <tarball>" >&2
  exit 1
}
tarball="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
repo="$(cd "$(dirname "$0")/.." && pwd)"

project="$(mktemp -d)"
trap 'rm -rf "$project"' EXIT
cd "$project"

echo '{ "private": true }' > package.json
npm install --ignore-scripts --no-audit --no-fund "$tarball"

checked='@wiser/schema'
node -e "require('@wiser/schema')"

cat > smoke.ts <<'EOF'
import { JobPosting } from '@wiser/schema';

export const title = (posting: JobPosting): string => posting.job_title;
EOF

# @wiser/schema/zod exists once the checkout has zod/package.json, as master
# does. The checkout decides, not the tarball: a tarball that lost the entry
# has to fail here, not skip the check.
if [[ -f "$repo/zod/package.json" ]]; then
  checked+=' and @wiser/schema/zod'
  node -e "require('@wiser/schema/zod')"

  cat >> smoke.ts <<'EOF'

import * as zodEntry from '@wiser/schema/zod';

export const zodEntryLoaded: object = zodEntry;
EOF
fi

# Same module, lib and default-import settings as tsconfig.json on master,
# whose declarations import zod. Declaration files are checked, not skipped.
"$repo/node_modules/.bin/tsc" --noEmit --strict \
  --module commonjs --moduleResolution node --lib es6,dom \
  --allowSyntheticDefaultImports smoke.ts

echo "smoke-test: $(basename "$tarball") installs; $checked load and type-check"
