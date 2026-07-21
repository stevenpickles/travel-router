#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

required_files=(
  versions.env packages.txt packages.manifest.lock Makefile README.md LICENSE SECURITY.md
  files/etc/config/network files/etc/config/firewall files/etc/config/dhcp
  files/usr/sbin/travel-router-ethernet-mode
  files/usr/sbin/travel-router-connectivity
  files/usr/sbin/travel-router-radio-discovery
  files/usr/sbin/travel-router-wireless-diagnostics
  .github/workflows/build.yml
)
for path in "${required_files[@]}"; do
  [[ -s "${PROJECT_ROOT}/${path}" ]] || die "required project file is missing or empty: ${path}"
done

note 'checking shell syntax'
while IFS= read -r -d '' script; do
  case "${script}" in
    "${PROJECT_ROOT}"/files/*) sh -n "${script}" ;;
    *) bash -n "${script}" ;;
  esac
done < <(find "${PROJECT_ROOT}/scripts" "${PROJECT_ROOT}/tests/shell" "${PROJECT_ROOT}/files/usr/sbin" "${PROJECT_ROOT}/files/etc/uci-defaults" -type f -print0)

if command -v shellcheck >/dev/null 2>&1; then
  note 'running ShellCheck'
  mapfile -d '' shell_files < <(find "${PROJECT_ROOT}/scripts" "${PROJECT_ROOT}/tests/shell" "${PROJECT_ROOT}/files/usr/sbin" "${PROJECT_ROOT}/files/etc/uci-defaults" -type f -print0)
  shellcheck -x -P SCRIPTDIR "${shell_files[@]}"
else
  note 'ShellCheck not installed; CI will enforce it'
fi

if grep -RIn $'\r' "${PROJECT_ROOT}" --exclude-dir=.git --exclude-dir=cache --exclude-dir=build --exclude-dir=output --exclude-dir=private; then
  die 'CRLF line endings found'
fi
if grep -RInE '[[:blank:]]+$' "${PROJECT_ROOT}" --exclude='*.md' --exclude-dir=.git --exclude-dir=cache --exclude-dir=build --exclude-dir=output --exclude-dir=private; then
  die 'trailing whitespace found'
fi

"${SCRIPT_DIR}/check-secrets.sh"
"${PROJECT_ROOT}/tests/shell/run.sh"
"${SCRIPT_DIR}/check-packages.sh"
note 'all repository validations passed'
