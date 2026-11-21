#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Prints `<area>=true|false` lines for GitHub Actions outputs: which CI areas the changes since $1 touch.
# With no usable base (first push of a branch), every area runs.
set -euo pipefail

base="${1:-}"
if [[ -z "$base" || "$base" =~ ^0+$ ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then
  changed=""
  all=true
else
  changed="$(git diff --name-only "$base" HEAD)"
  all=false
fi

# Changes to CI itself rerun every area.
ci='^\.github/(workflows|actions)/|^scripts/ci-changes\.sh$'
js="^(package\\.json|pnpm-lock\\.yaml|pnpm-workspace\\.yaml|\\.oxfmtrc\\.json|\\.oxlintrc\\.json)$|$ci"

pattern() {
  case "$1" in
  spec) echo "^spec/|$js" ;;
  server) echo "^server/|^spec/generated/typescript/|^spec/package\\.json$|$js" ;;
  app) echo "^app/|^spec/generated/openapi\\.yaml$|$ci" ;;
  esac
}

for area in spec server app; do
  if [[ "$all" == true ]] || grep -Eq "$(pattern "$area")" <<<"$changed"; then
    echo "$area=true"
  else
    echo "$area=false"
  fi
done
