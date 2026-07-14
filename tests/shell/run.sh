#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
for test_file in "${ROOT}"/tests/shell/test-*.sh; do
  "${test_file}"
done
