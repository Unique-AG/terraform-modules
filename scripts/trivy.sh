#!/bin/bash
# SPDX-SnippetBegin
# SPDX-License-Identifier: Proprietary
# SPDX-SnippetCopyrightText: 2024 © Unique AG
# SPDX-SnippetEnd
echo "Running Trivy for Terraform scanning"

# .github/checkov holds checkov's test fixtures, which break rules on purpose.
CMD="docker run --rm -v "$(pwd):/workdir" aquasec/trivy@sha256:bcc376de8d77cfe086a917230e818dc9f8528e3c852f7b1aff648949b6258d1c config --ignorefile /workdir/.github/configs/trivyignore.yaml --skip-dirs /workdir/.github/checkov" # v0.69.3

# Check if output file path is provided as argument
if [ -n "$1" ]; then
  TRIVY_OUTPUT_FILE="/workdir/$1"
  touch "$TRIVY_OUTPUT_FILE"
  chmod 666 "$TRIVY_OUTPUT_FILE"
  CMD="$CMD --format sarif -o $TRIVY_OUTPUT_FILE"
fi

CMD="$CMD /workdir"

eval "$CMD"