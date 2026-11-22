#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds an unsigned installer package that puts Komado.app in /Applications:
#   scripts/build-pkg.sh <output.pkg>
# Signing it with the Developer ID Installer certificate and notarizing it happen in komado-ops
# (D-095); this package is for testing the installer and for builds from source.
set -euo pipefail

output="${1:?usage: scripts/build-pkg.sh <output.pkg>}"
# Resolved before changing directory, so a relative path means the caller's directory.
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
root="$(git rev-parse --show-toplevel)"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

cd "$root/app"
xcodegen generate --quiet
xcodebuild -project Komado.xcodeproj -scheme Komado -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$build/derived" \
  -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO build >"$build/xcodebuild.log" 2>&1 ||
  {
    tail -20 "$build/xcodebuild.log"
    exit 1
  }

app="$build/derived/Build/Products/Release/Komado.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
pkgbuild --component "$app" --install-location /Applications \
  --identifier dev.komado.app.pkg --version "$version" "$output"
