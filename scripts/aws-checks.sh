#!/bin/bash
# SPDX-SnippetBegin
# SPDX-License-Identifier: Proprietary
# SPDX-SnippetCopyrightText: 2026 © Unique AG
# SPDX-SnippetEnd
# Lints its scripts and workflow, then checks modules/aws-* against AWS-STANDARD.md with TFLint, trivy
# (blocking at high and above), checkov and terraform test. tf.validate.yaml covers fmt, docs, examples.
set -euo pipefail
shopt -s nullglob

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/images.sh
source "$REPO_ROOT/scripts/images.sh"
cd "$REPO_ROOT"

CUSTOM_CHECKS=CKV_UQ_AWS_1,CKV_UQ_AWS_2,CKV2_UQ_AWS_3,CKV_UQ_AWS_4

in_docker() {
  docker run --rm -e PYTHONDONTWRITEBYTECODE=1 -v "$REPO_ROOT:/workdir" -w /workdir "$@"
}

# checkov and trivy skip a directory they can't see and still exit 0, so make sure
# the containers see the repository before trusting any result.
if ! docker run --rm -v "$REPO_ROOT:/workdir" --entrypoint test "$CHECKOV_IMAGE" -f /workdir/scripts/aws-checks.sh; then
  echo "::error::docker can't see ${REPO_ROOT}; share the path with docker and run again"
  exit 1
fi

# actionlint also runs shellcheck on the workflow's run blocks.
echo "shellcheck and actionlint"
in_docker --entrypoint shellcheck "$ACTIONLINT_IMAGE" -x scripts/aws-checks.sh scripts/images.sh
in_docker "$ACTIONLINT_IMAGE" .github/workflows/aws.validate.yaml

# Every custom check passes in tests/pass, which fails nothing, and fails in tests/fail,
# so a check that stops matching can't pass the modules unnoticed.
echo "Testing the custom checks"
expected=$(tr ',' '\n' <<< "$CUSTOM_CHECKS" | sort -u | paste -sd, -)
passes=$(in_docker "$CHECKOV_IMAGE" -d .github/checkov/aws/tests/pass --framework terraform \
  --external-checks-dir .github/checkov/aws --check "$CUSTOM_CHECKS" -o json --soft-fail)
passed=$(jq -r '.results.passed_checks[].check_id' <<< "$passes" | sort -u | paste -sd, -)
failed_count=$(jq '.results.failed_checks | length' <<< "$passes")
if [ "$passed" != "$expected" ] || [ "$failed_count" -ne 0 ]; then
  echo "::error::.github/checkov/aws/tests/pass should pass ${expected} and fail nothing; it passed ${passed:-nothing} and failed ${failed_count}"
  exit 1
fi
results=$(in_docker "$CHECKOV_IMAGE" -d .github/checkov/aws/tests/fail --framework terraform \
  --external-checks-dir .github/checkov/aws --check "$CUSTOM_CHECKS" -o json --soft-fail)
failed=$(jq -r '.results.failed_checks[].check_id' <<< "$results" | sort -u | paste -sd, -)
if [ "$failed" != "$expected" ]; then
  echo "::error::.github/checkov/aws/tests/fail should fail ${expected}; it failed ${failed:-nothing}"
  exit 1
fi
# Each resource in tests/fail fails exactly one check, so a fixture that stops failing is caught.
stray=$(jq -r '(.results.failed_checks | group_by(.resource) | map({(.[0].resource): length}) | add // {}) as $n
  | [(.results.passed_checks + .results.failed_checks)[].resource] | unique
  | map(select(($n[.] // 0) != 1)) | join(",")' <<< "$results")
if [ -n "$stray" ]; then
  echo "::error::each resource in .github/checkov/aws/tests/fail should fail exactly one check: ${stray}"
  exit 1
fi
judged=$(jq '[(.results.passed_checks + .results.failed_checks)[].resource] | unique | length' <<< "$results")
declared=$(grep -cE '^(resource|data) "' .github/checkov/aws/tests/fail/main.tf)
if [ "$judged" -ne "$declared" ]; then
  echo "::error::checkov judged ${judged} of the ${declared} resources in .github/checkov/aws/tests/fail"
  exit 1
fi

modules=(modules/aws-*/)
if [ ${#modules[@]} -eq 0 ]; then
  echo "No AWS modules yet; only the custom checks were tested."
  exit 0
fi

# From the repository root, as trivy.sh, so findings match trivyignore.yaml's repo-relative paths.
echo "::group::trivy"
skip=(--skip-dirs /workdir/.github)
for dir in modules/*/; do
  [[ "$dir" == modules/aws-*/ ]] || skip+=(--skip-dirs "/workdir/${dir%/}")
done
in_docker "$TRIVY_IMAGE" config --quiet --ignorefile /workdir/.github/configs/trivyignore.yaml \
  --severity HIGH,CRITICAL --exit-code 1 "${skip[@]}" /workdir
echo "::endgroup::"

for module in "${modules[@]}"; do
  module="${module%/}"
  echo "::group::${module}"

  tests=("$module"/tests/*.tftest.hcl)
  if [ ${#tests[@]} -eq 0 ]; then
    echo "::error::${module} has no tests/*.tftest.hcl (AWS-STANDARD.md IAC-12)"
    exit 1
  fi

  echo "TFLint"
  in_docker "$TFLINT_IMAGE" --chdir "$module" --config /workdir/.github/configs/aws/tflint.hcl

  # CKV_UQ_AWS_1 replaces CKV_AWS_61, as in the landing zone.
  echo "checkov"
  in_docker "$CHECKOV_IMAGE" -d "$module" --framework terraform --quiet --compact \
    --external-checks-dir .github/checkov/aws --skip-check CKV_AWS_61

  # IAC-12: tests run without cloud credentials, so a local run can't apply anything either.
  echo "terraform test"
  # init writes a lock file into the module, which terraform-docs would read; remove it afterwards.
  trap 'rm -f "$module/.terraform.lock.hcl"' EXIT
  terraform -chdir="$module" init -backend=false -input=false -upgrade
  env -i PATH="$PATH" HOME="$HOME" ${TF_DATA_DIR:+TF_DATA_DIR="$TF_DATA_DIR"} \
    ${TF_CLI_CONFIG_FILE:+TF_CLI_CONFIG_FILE="$TF_CLI_CONFIG_FILE"} \
    AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null \
    AWS_EC2_METADATA_DISABLED=true terraform -chdir="$module" test
  rm -f "$module/.terraform.lock.hcl"
  trap - EXIT

  echo "::endgroup::"
done

echo "Checked ${#modules[@]} AWS module(s)."
