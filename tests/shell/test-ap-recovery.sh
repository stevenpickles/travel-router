#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

utility=${ROOT}/files/usr/sbin/travel-router-ap-recover
hook=${ROOT}/files/etc/hotplug.d/ieee80211/90-travel-router-ap-recover
mock_bin=${ROOT}/tests/shell/mock-ap-bin
tmp=$(mktemp -d)
trap 'rm -rf -- "${tmp}"' EXIT

ap_path='scb/fd500000.pcie/usb2/2-2/2-2:1.0'
mkdir -p "${tmp}/sys/devices/platform/${ap_path}" "${tmp}/phys/phy3" "${tmp}/phys/phy4"
mkdir -p "${tmp}/sys/devices/platform/scb/fd500000.pcie/usb2/2-1/2-1:1.0"
ln -s "${tmp}/sys/devices/platform/${ap_path}" "${tmp}/phys/phy4/device"
ln -s "${tmp}/sys/devices/platform/scb/fd500000.pcie/usb2/2-1/2-1:1.0" "${tmp}/phys/phy3/device"

export MOCK_AP_PATH=${ap_path}
export MOCK_AP_STATE_FILE=${tmp}/ap-state
export MOCK_UBUS_LOG=${tmp}/ubus.log
export TR_AP_RECOVER_UCI=${mock_bin}/uci
export TR_AP_RECOVER_UBUS=${mock_bin}/ubus
export TR_AP_RECOVER_IW=${mock_bin}/iw
export TR_AP_RECOVER_LOGGER=/bin/true
export TR_AP_RECOVER_SLEEP=/bin/true
export TR_AP_RECOVER_PHY_ROOT=${tmp}/phys
export TR_AP_RECOVER_LOCK_FILE=${tmp}/recover.lock
export TR_AP_RECOVER_LAST_FILE=${tmp}/recover.last
export TR_AP_RECOVER_VERBOSE=1

output=$(${utility} status phy4)
assert_contains "${output}" 'radio=radio2' 'AP path-to-radio match'
assert_contains "${output}" 'ap=missing' 'missing AP status'

: >"${MOCK_UBUS_LOG}"
MOCK_AP_DISABLED=1 ${utility} recover phy4
[[ ! -s ${MOCK_UBUS_LOG} ]] || fail 'disabled AP triggered recovery'

: >"${MOCK_UBUS_LOG}"
${utility} recover phy3
[[ ! -s ${MOCK_UBUS_LOG} ]] || fail 'unrelated PHY triggered AP recovery'

printf '%s\n' active >"${MOCK_AP_STATE_FILE}"
: >"${MOCK_UBUS_LOG}"
${utility} recover phy4
[[ ! -s ${MOCK_UBUS_LOG} ]] || fail 'healthy AP triggered recovery'

: >"${MOCK_AP_STATE_FILE}"
: >"${MOCK_UBUS_LOG}"
rm -f -- "${TR_AP_RECOVER_LAST_FILE}"
${utility} recover phy4
assert_contains "$(cat "${MOCK_UBUS_LOG}")" 'call network.wireless down {"device":"radio2"}' 'radio-specific teardown'
assert_contains "$(cat "${MOCK_UBUS_LOG}")" 'call network reload' 'network refresh between radio operations'
assert_contains "$(cat "${MOCK_UBUS_LOG}")" 'call network.wireless up {"device":"radio2"}' 'radio-specific startup'
[[ -s ${MOCK_AP_STATE_FILE} ]] || fail 'AP did not become active after recovery'
if grep -Fq 'radio1' "${MOCK_UBUS_LOG}"; then
  fail 'AP recovery touched the station radio'
fi

: >"${MOCK_AP_STATE_FILE}"
before=$(wc -l <"${MOCK_UBUS_LOG}")
${utility} recover phy4
after=$(wc -l <"${MOCK_UBUS_LOG}")
assert_eq "${before}" "${after}" 'repeated recovery was not rate-limited'

export MOCK_HOTPLUG_LOG=${tmp}/hotplug.log
: >"${MOCK_HOTPLUG_LOG}"
ACTION=remove DEVICENAME=phy4 \
  TR_AP_RECOVER_WORKER=${mock_bin}/hotplug-worker \
  TR_AP_RECOVER_HOTPLUG_DELAY=0 "${hook}"
[[ ! -s ${MOCK_HOTPLUG_LOG} ]] || fail 'remove event triggered recovery'

ACTION=add DEVICENAME=phy4 \
  TR_AP_RECOVER_WORKER=${mock_bin}/hotplug-worker \
  TR_AP_RECOVER_HOTPLUG_DELAY=0 "${hook}"
for _ in {1..20}; do
  [[ -s ${MOCK_HOTPLUG_LOG} ]] && break
  sleep 0.05
done
assert_contains "$(cat "${MOCK_HOTPLUG_LOG}")" 'recover phy4' 'add event did not invoke recovery worker'

printf '%s\n' 'PASS: path-bound AP hotplug recovery and safety guards'
