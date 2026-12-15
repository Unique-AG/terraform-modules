#!/bin/bash
# SPDX-SnippetBegin
# SPDX-License-Identifier: Proprietary
# SPDX-SnippetCopyrightText: 2026 © Unique AG
# SPDX-SnippetEnd
# Fails when a workflow uses an action with a known GitHub advisory, with zizmor's online
# known-vulnerable-actions audit. Needs Docker and a GitHub token (GH_TOKEN, else `gh auth token`).
set -euo pipefail
cd "$(dirname "$0")/.."

ZIZMOR_IMAGE="ghcr.io/zizmorcore/zizmor@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516" # v1.33.1
KNOWN='[.[] | select(.ident == "known-vulnerable-actions")] | length'

if [ -z "${GH_TOKEN:-}" ]; then
  GH_TOKEN=$(gh auth token) || { echo "::error::set GH_TOKEN or log in with gh: zizmor needs a token for the advisory lookup"; exit 1; }
fi
export GH_TOKEN

scan() {
  docker run --rm -i -e GH_TOKEN -v "$(pwd):/src:ro" -w /src "$ZIZMOR_IMAGE" \
    --format json --no-exit-codes --no-progress --quiet "$@"
}

echo "Looking up every action in GitHub's advisories"

# A release with an advisory must be flagged first, so a lookup that never ran can't pass.
if ! printf '%s\n' 'name: fixture' 'on: pull_request' 'permissions: {}' 'jobs:' '  t:' \
  '    runs-on: ubuntu-latest' '    steps:' \
  '      - uses: tj-actions/changed-files@1754cd4b9e661d1f0eced3b33545a8d8b3bc46d8' |
  scan - | jq -e "$KNOWN > 0" >/dev/null; then
  echo "::error::zizmor didn't flag tj-actions/changed-files v44.5.0 (GHSA-mrrh-fwg8-r2c3): the advisory lookup didn't run"
  exit 1
fi

# Every workflow and action git tracks or would add, also those a .gitignore pattern matches.
list=$(mktemp)
trap 'rm -f "$list"' EXIT
git ls-files -z --cached --others --exclude-standard -- ':(glob).github/workflows/*.yml' \
  ':(glob).github/workflows/*.yaml' ':(glob)**/action.yml' ':(glob)**/action.yaml' >"$list"
inputs=()
while IFS= read -r -d '' f; do
  if [ -e "$f" ]; then inputs+=("$f"); fi
done <"$list"
[ ${#inputs[@]} -gt 0 ] || { echo "::error::no workflows or actions found to scan"; exit 1; }
results=$(scan "${inputs[@]}")
jq -r '.[] | select(.ident == "known-vulnerable-actions") | .locations[]
  | select(.symbolic.kind == "Primary")
  | "::error file=\(.symbolic.key.Local.verbatim_path | ltrimstr("./")),line=\(.concrete.location.start_point.row + 1)::\(.symbolic.annotation)"' <<<"$results"
jq -e "$KNOWN == 0" <<<"$results" >/dev/null
echo "No action with a known advisory"
