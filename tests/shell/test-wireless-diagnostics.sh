#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

collector=${ROOT}/files/usr/sbin/travel-router-wireless-diagnostics
wrapper=${ROOT}/files/usr/sbin/travel-router-radio-discovery

[[ -x "${collector}" ]] || fail 'wireless diagnostic collector is not executable'
[[ -x "${wrapper}" ]] || fail 'radio discovery compatibility wrapper is not executable'

grep -Fq 'credential_metadata' "${collector}" || fail 'collector does not summarize credential presence safely'
grep -Fq 'value redacted' "${collector}" || fail 'collector lacks explicit credential redaction'
grep -Fq 'SSID values redacted' "${collector}" || fail 'collector lacks explicit SSID redaction'
grep -Fq 'mktemp /tmp/travel-router-wireless-status.XXXXXX' "${collector}" || fail 'runtime status is not captured in a private temporary file'

if grep -Fq 'run_optional uci show wireless' "${collector}"; then
	fail 'collector prints raw wireless UCI configuration'
fi
if grep -Fq 'run_optional ubus call network.wireless status' "${collector}"; then
	fail 'collector prints raw wireless runtime status'
fi

grep -Fq 'exec /usr/sbin/travel-router-wireless-diagnostics "$@"' "${wrapper}" ||
	fail 'legacy discovery command does not use the safe collector'

printf '%s\n' 'PASS: wireless diagnostics omit raw credential-bearing configuration'
