#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_versions

rm -rf -- "${BUILD_DIR}" "${OUTPUT_DIR}"
if [[ "${1:-}" == '--dist' ]]; then
  rm -rf -- "${CACHE_DIR}"
fi
