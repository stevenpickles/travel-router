#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_versions

require_command curl
require_command sha256sum
require_command tar
require_command zstd
mkdir -p -- "${CACHE_DIR}"

verify_archive() {
  local actual
  [[ -f "${ARCHIVE_PATH}" ]] || return 1
  actual=$(sha256_file "${ARCHIVE_PATH}")
  [[ "${actual}" == "${IMAGEBUILDER_SHA256}" ]]
}

if verify_archive; then
  note "using verified cached archive ${ARCHIVE_PATH}"
else
  [[ ! -e "${ARCHIVE_PATH}" ]] || rm -f -- "${ARCHIVE_PATH}"
  note "downloading ${IMAGEBUILDER_URL}"
  curl --fail --location --proto '=https' --tlsv1.2 \
    --output "${ARCHIVE_PATH}.part" "${IMAGEBUILDER_URL}"
  actual=$(sha256_file "${ARCHIVE_PATH}.part")
  if [[ "${actual}" != "${IMAGEBUILDER_SHA256}" ]]; then
    rm -f -- "${ARCHIVE_PATH}.part"
    die "Image Builder checksum mismatch: expected ${IMAGEBUILDER_SHA256}, got ${actual}"
  fi
  mv -- "${ARCHIVE_PATH}.part" "${ARCHIVE_PATH}"
fi

if [[ ! -d "${IMAGEBUILDER_DIR}" ]]; then
  note "extracting Image Builder"
  tar --zstd -xf "${ARCHIVE_PATH}" -C "${CACHE_DIR}"
fi

[[ -f "${IMAGEBUILDER_DIR}/Makefile" ]] || die 'extracted Image Builder is incomplete'
printf '%s\n' "${IMAGEBUILDER_DIR}"
