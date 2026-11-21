#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Lists tracked source files that lack the SPDX header required by docs/spec.md section 2.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

missing=0
while IFS= read -r -d '' file; do
  if ! head -n 3 "$file" | grep -q 'SPDX-License-Identifier: Apache-2.0'; then
    echo "missing SPDX header: $file"
    missing=1
  fi
done < <(git ls-files -z -- '*.ts' '*.tsp' '*.swift' '*.sh' ':(glob).github/**/*.yml' ':!:spec/generated/**' ':!:app/Vendor/**')

exit "$missing"
