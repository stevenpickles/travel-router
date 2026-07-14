#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_versions

"${SCRIPT_DIR}/download-imagebuilder.sh" >/dev/null
packages=$(package_arguments)
manifest_tmp=$(mktemp)
trap 'rm -f -- "${manifest_tmp}"' EXIT

note "resolving packages for ${OPENWRT_PROFILE}"
make -s --no-print-directory -C "${IMAGEBUILDER_DIR}" manifest \
  PROFILE="${OPENWRT_PROFILE}" PACKAGES="${packages}" >"${manifest_tmp}"

if [[ -f "${PROJECT_ROOT}/packages.manifest.lock" ]]; then
  if ! diff -u "${PROJECT_ROOT}/packages.manifest.lock" "${manifest_tmp}"; then
    die 'resolved package manifest differs from packages.manifest.lock; review feed changes explicitly'
  fi
else
  die 'packages.manifest.lock is missing'
fi

note 'package selection and locked dependency manifest verified'
