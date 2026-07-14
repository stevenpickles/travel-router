#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)

# Values populated here are consumed by scripts that source this library.
# shellcheck disable=SC2034
load_versions() {
  # shellcheck disable=SC1091
  source "${PROJECT_ROOT}/versions.env"
  IMAGEBUILDER_URL="${OPENWRT_DOWNLOAD_BASE}/${IMAGEBUILDER_ARCHIVE}"
  CACHE_DIR=${CACHE_DIR:-"${PROJECT_ROOT}/cache"}
  BUILD_DIR=${BUILD_DIR:-"${PROJECT_ROOT}/build"}
  OUTPUT_DIR=${OUTPUT_DIR:-"${PROJECT_ROOT}/output"}
  ARCHIVE_PATH="${CACHE_DIR}/${IMAGEBUILDER_ARCHIVE}"
  IMAGEBUILDER_DIR="${CACHE_DIR}/${IMAGEBUILDER_ARCHIVE%.tar.zst}"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

note() {
  printf '==> %s\n' "$*"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

package_arguments() {
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "${PROJECT_ROOT}/packages.txt" | tr '\n' ' '
}

sha256_file() {
  sha256sum "$1" | awk '{print $1}'
}
