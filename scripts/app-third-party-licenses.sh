#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Writes app/resources/licenses/ThirdPartyLicenses.txt, the full license texts of the packages the
# app, komado-mcp and komado-hook link, from local package checkouts. Run from the repository root
# after `swift build` in app/ and an Xcode build (for Sparkle), whenever app dependencies change:
#   scripts/app-third-party-licenses.sh [checkouts-dir ...]
set -euo pipefail

out=app/resources/licenses/ThirdPartyLicenses.txt
# Linked into a shipped binary. Build-time only packages (swift-openapi-generator, OpenAPIKit,
# Yams, swift-nio and the argument parser) are not listed.
packages=(
  eventsource
  Sparkle
  SQLCipher.swift
  swift-collections
  swift-http-types
  swift-log
  swift-openapi-runtime
  swift-openapi-urlsession
  swift-sdk
  swift-system
  TOMLKit
)

dirs=("$@")
if [[ ${#dirs[@]} -eq 0 ]]; then
  dirs=(app/.build/checkouts)
  while IFS= read -r dir; do dirs+=("$dir"); done < <(
    find "$HOME/Library/Developer/Xcode/DerivedData" .output -path '*/SourcePackages/checkouts' -type d 2>/dev/null
  )
fi

locate() {
  local dir
  for dir in "${dirs[@]}"; do
    if [[ -d "$dir/$1" ]]; then
      echo "$dir/$1"
      return
    fi
  done
  echo "No checkout of $1 in: ${dirs[*]}" >&2
  exit 1
}

section() { # name, directory holding the license file
  local file
  file=$(find "$2" -maxdepth 1 -type f \( -iname 'license*' -o -iname 'copying*' \) | sort | head -n 1)
  [[ -n "$file" ]] || {
    echo "No license file in $2" >&2
    exit 1
  }
  printf '%s\n\n' "------------------------------------------------------------------------"
  printf '%s\n\n' "$1"
  cat "$file"
  if [[ -f "$2/NOTICE.txt" ]]; then
    printf '\n%s\n\n' "NOTICE"
    cat "$2/NOTICE.txt"
  fi
  printf '\n'
}

mkdir -p "$(dirname "$out")"
{
  printf '%s\n' "Third-party software in komado (Komado.app, komado-mcp and komado-hook)."
  printf '%s\n\n' "komado itself is licensed under the Apache License, Version 2.0 (see LICENSE and NOTICE)."
  section "GRDB" app/Vendor/GRDB
  for name in "${packages[@]}"; do
    section "$name" "$(locate "$name")"
  done
  # TOMLKit vendors toml++, whose license lives in the header it ships.
  printf '%s\n\n' "------------------------------------------------------------------------"
  printf '%s\n\n' "toml++ (in TOMLKit)"
  sed -n '/^\/\/ MIT License/,/OTHER DEALINGS IN THE SOFTWARE\./p' \
    "$(locate TOMLKit)/Sources/CTOML/Sources/toml.hpp" | sed -E 's#^// ?##'
} >"$out"
echo "Wrote $out"
