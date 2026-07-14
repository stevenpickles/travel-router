#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

missing=0
for command_name in awk bash curl git gzip make sed sha256sum tar zstd; do
  if command -v "${command_name}" >/dev/null 2>&1; then
    printf '%-12s %s\n' "${command_name}" "$(command -v "${command_name}")"
  else
    printf '%-12s MISSING\n' "${command_name}" >&2
    missing=1
  fi
done

if ! awk --version 2>/dev/null | grep -q 'GNU Awk'; then
  printf '%-12s GNU awk required\n' awk >&2
  missing=1
fi

if command -v docker >/dev/null 2>&1; then
  docker --version
elif command -v podman >/dev/null 2>&1; then
  podman --version
else
  printf '%s\n' 'container runtime: not installed (optional)'
fi

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  printf 'host: %s\n' "${PRETTY_NAME:-unknown Linux}"
fi

((missing == 0)) || die 'install the missing required host commands'
