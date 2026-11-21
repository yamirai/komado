#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Vendors GRDB into app/Vendor/GRDB from GRDB_TAG with only Package.swift changed, by
# app/Vendor/GRDB.patch, to build with SQLCipher (D-091). The tests and the DocC catalog are not
# vendored.
#   scripts/vendor-grdb.sh          refresh app/Vendor/GRDB
#   scripts/vendor-grdb.sh --check  fail when app/Vendor/GRDB differs from what a refresh makes
set -euo pipefail

GRDB_TAG=v7.12.0

cd "$(git rev-parse --show-toplevel)"
dest=app/Vendor/GRDB
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$GRDB_TAG" \
  https://github.com/groue/GRDB.swift.git "$work/src"
mkdir -p "$work/out/Sources"
cp -R "$work/src/GRDB" "$work/out/GRDB"
rm -rf "$work/out/GRDB/Documentation.docc"
cp -R "$work/src/Sources/GRDBSQLCipher" "$work/out/Sources/GRDBSQLCipher"
cp "$work/src/LICENSE" "$work/src/Package.swift" "$work/out/"
patch --quiet --directory "$work/out" -p1 <app/Vendor/GRDB.patch

if [[ ${1:-} == --check ]]; then
  # .swiftpm is Xcode's per-checkout state, ignored by git.
  if ! diff -r -x .swiftpm "$work/out" "$dest" >/dev/null; then
    echo "$dest differs from GRDB $GRDB_TAG with app/Vendor/GRDB.patch; run scripts/vendor-grdb.sh" >&2
    exit 1
  fi
  exit 0
fi

rm -rf "$dest"
cp -R "$work/out" "$dest"
echo "Vendored GRDB $GRDB_TAG into $dest"
