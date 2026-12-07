#!/bin/bash
# SPDX-SnippetBegin
# SPDX-License-Identifier: Proprietary
# SPDX-SnippetCopyrightText: 2026 © Unique AG
# SPDX-SnippetEnd
# Scanner and linter images from .github/images/docker-compose.yml, which Dependabot keeps up to date.
# The scripts that source this file use the variables.
IMAGES_FILE="$(dirname "${BASH_SOURCE[0]}")/../.github/images/docker-compose.yml"
image() {
  local ref
  ref=$(sed -n "s#^ *image: *\([^ ]*/$1:[^ @]*@sha256:[0-9a-f]\{64\}\) *\$#\1#p" "$IMAGES_FILE")
  [ "$(printf '%s' "$ref" | grep -c .)" -eq 1 ] || { echo "::error::$IMAGES_FILE needs one $1 image pinned by tag and digest" >&2; return 1; }
  printf '%s\n' "$ref"
}
# shellcheck disable=SC2034
TRIVY_IMAGE=$(image trivy) && CHECKOV_IMAGE=$(image checkov) && TFLINT_IMAGE=$(image tflint) &&
  ACTIONLINT_IMAGE=$(image actionlint) || exit 1
