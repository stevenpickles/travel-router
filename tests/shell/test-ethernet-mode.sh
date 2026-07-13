#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"
export PATH="${ROOT}/tests/shell/mock-bin:${PATH}"
utility="${ROOT}/files/usr/sbin/travel-router-ethernet-mode"

output=$(MOCK_UCI_MODE=lan "${utility}" status)
assert_contains "${output}" 'selected mode: lan' 'LAN status'
assert_contains "${output}" 'br-lan ports: eth0' 'LAN bridge membership'

output=$(MOCK_UCI_MODE=wan "${utility}" status)
assert_contains "${output}" 'selected mode: wan' 'WAN status'
assert_contains "${output}" 'ethwan device: eth0' 'WAN device membership'

output=$(MOCK_UCI_MODE=lan "${utility}" lan)
assert_contains "${output}" 'already in lan mode' 'LAN idempotence'
output=$(MOCK_UCI_MODE=wan "${utility}" wan)
assert_contains "${output}" 'already in wan mode' 'WAN idempotence'

if "${utility}" invalid >/dev/null 2>&1; then
  fail 'invalid mode unexpectedly succeeded'
fi

printf '%s\n' 'PASS: Ethernet mode status, validation, and idempotence'
