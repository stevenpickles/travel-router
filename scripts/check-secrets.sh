#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

cd -- "${PROJECT_ROOT}"
mapfile -d '' files < <(git ls-files --cached --others --exclude-standard -z)
(( ${#files[@]} > 0 )) || exit 0

patterns=(
  '-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----'
  'github_pat_[A-Za-z0-9_]{20,}'
  'gh[pousr]_[A-Za-z0-9]{30,}'
  'tskey-(auth|api|client)-[A-Za-z0-9_-]{10,}'
  "(api[_-]?key|access[_-]?token)[[:space:]]*[:=][[:space:]]*['\"][A-Za-z0-9_./+=-]{16,}['\"]"
  "private[_-]?key[[:space:]]*[:=][[:space:]]*['\"][A-Za-z0-9+/]{43}=['\"]"
  "(password|passwd)[[:space:]]*[:=][[:space:]]*['\"][^<][^'\"]{7,}['\"]"
)

failed=0
for pattern in "${patterns[@]}"; do
  if grep -nEI --binary-files=without-match -- "${pattern}" "${files[@]}"; then
    failed=1
  fi
done

while IFS= read -r env_file; do
  case "${env_file}" in
    .env.example|*/.env.example) ;;
    *) printf 'secret-bearing environment file is not allowed: %s\n' "${env_file}" >&2; failed=1 ;;
  esac
done < <(printf '%s\n' "${files[@]}" | grep -E '(^|/)\.env($|\.)' || true)

((failed == 0)) || die 'possible secret material found; replace it with an obvious placeholder or keep it under private/'
note 'no likely secrets found in public project content'
