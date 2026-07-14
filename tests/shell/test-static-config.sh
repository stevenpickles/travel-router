#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

network=${ROOT}/files/etc/config/network
dhcp=${ROOT}/files/etc/config/dhcp
firewall=${ROOT}/files/etc/config/firewall
wireless=${ROOT}/files/etc/config/wireless

grep -A4 "config interface 'loopback'" "${network}" | grep -Fq "option device 'lo'" || fail 'loopback interface is missing'
grep -A4 "config interface 'loopback'" "${network}" | grep -Fq "option ipaddr '127.0.0.1'" || fail 'loopback address is missing'
grep -Fq "option ipaddr '192.168.10.1'" "${network}" || fail 'LAN address is not pinned'
grep -Fq "list ports 'eth0'" "${network}" || fail 'Ethernet is not LAN by default'
grep -A3 "config interface 'ethwan'" "${network}" | grep -Fq "option proto 'none'" || fail 'Ethernet WAN must be inactive initially'
grep -Fq "option start '100'" "${dhcp}" || fail 'DHCP start mismatch'
grep -Fq "option limit '150'" "${dhcp}" || fail 'DHCP limit mismatch'
grep -Fq "option masq '1'" "${firewall}" || fail 'WAN masquerading is missing'
grep -A2 'config forwarding' "${firewall}" | grep -Fq "option src 'lan'" || fail 'LAN forwarding is missing'
grep -A3 'config forwarding' "${firewall}" | grep -Fq "option dest 'wan'" || fail 'LAN forwarding destination mismatch'
if grep -Eq "dest_port '(22|80|443)'" "${firewall}"; then
  fail 'management port is explicitly allowed through the firewall'
fi
[[ $(grep -c "option disabled '1'" "${wireless}") -eq 4 ]] || fail 'all public wireless device/interface sections must be disabled'
if grep -Eq "option (key|password)" "${wireless}"; then
  fail 'public wireless configuration contains a credential field'
fi

printf '%s\n' 'PASS: static network, DHCP, firewall, and wireless policy'
