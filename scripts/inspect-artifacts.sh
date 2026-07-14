#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_versions

[[ -d "${OUTPUT_DIR}" ]] || die 'output directory does not exist; run make image first'
for required in SHA256SUMS build-metadata.txt imagebuilder-command.txt packages.manifest; do
  [[ -s "${OUTPUT_DIR}/${required}" ]] || die "missing or empty artifact: ${required}"
done

shopt -s nullglob
factory=("${OUTPUT_DIR}"/*-rpi-4-squashfs-factory.img.gz)
sysupgrade=("${OUTPUT_DIR}"/*-rpi-4-squashfs-sysupgrade.img.gz)
(( ${#factory[@]} == 1 )) || die 'expected exactly one SquashFS factory image'
(( ${#sysupgrade[@]} == 1 )) || die 'expected exactly one SquashFS sysupgrade image'

(
  cd -- "${OUTPUT_DIR}"
  sha256sum --check SHA256SUMS
)

grep -q "openwrt_version=${OPENWRT_VERSION}" "${OUTPUT_DIR}/build-metadata.txt" || die 'metadata version mismatch'
grep -q "profile=${OPENWRT_PROFILE}" "${OUTPUT_DIR}/build-metadata.txt" || die 'metadata profile mismatch'
note 'artifact set is complete and checksums are valid'
