#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

utility=${ROOT}/files/usr/sbin/travel-router-connectivity
tmp_dir=$(mktemp -d)
trap 'rm -rf -- "${tmp_dir}"' EXIT
mock_bin=${tmp_dir}/bin
runtime_dir=${tmp_dir}/run
state_file=${tmp_dir}/persistent/connectivity.state
mkdir -p "${mock_bin}" "${runtime_dir}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
printf '01234567-89ab-cdef-0123-456789abcdef\n' >"${tmp_dir}/boot_id"

cat >"${mock_bin}/uci" <<'EOF'
#!/bin/sh
case "${3:-}" in
travel_router.connectivity.interval) echo 10 ;;
travel_router.connectivity.timeout) echo 1 ;;
travel_router.connectivity.checkpoint_interval) echo 300 ;;
travel_router.connectivity.dns_name) echo connectivitycheck.gstatic.com ;;
travel_router.connectivity.probe_url) echo http://connectivitycheck.gstatic.com/generate_204 ;;
travel_router.connectivity.expected_status) echo 204 ;;
travel_router.connectivity.interface) echo 'wwan ethwan' ;;
esac
EOF

cat >"${mock_bin}/ifstatus" <<'EOF'
#!/bin/sh
phase=$(sed -n '1p' "${MOCK_STATE_DIR}/phase")
case "$1:${phase}" in
wwan:1) up=false ;;
wwan:*) up=true ;;
ethwan:*) up=false ;;
esac
printf 'up=%s\nl3_device=%s0\ndns=192.0.2.53\n' "${up}" "$1"
EOF

cat >"${mock_bin}/jsonfilter" <<'EOF'
#!/bin/sh
input=/dev/stdin
expression=''
while [ "$#" -gt 0 ]; do
	case "$1" in
	-i) input=$2; shift 2 ;;
	-e) expression=$2; shift 2 ;;
	*) shift ;;
	esac
done
case "${expression}" in
'@.up') sed -n 's/^up=//p' "${input}" ;;
'@.l3_device') sed -n 's/^l3_device=//p' "${input}" ;;
'@["dns-server"][*]') sed -n 's/^dns=//p' "${input}" ;;
esac
EOF

cat >"${mock_bin}/nslookup" <<'EOF'
#!/bin/sh
[ ! -f "${MOCK_STATE_DIR}/dns_fail" ]
EOF

cat >"${mock_bin}/curl" <<'EOF'
#!/bin/sh
[ ! -f "${MOCK_STATE_DIR}/web_fail" ] || exit 1
printf '204'
EOF

cat >"${mock_bin}/logger" <<'EOF'
#!/bin/sh
exit 0
EOF

cat >"${mock_bin}/sleep" <<'EOF'
#!/bin/sh
phase=$(sed -n '1p' "${MOCK_STATE_DIR}/phase")
phase=$((phase + 1))
printf '%s\n' "${phase}" >"${MOCK_STATE_DIR}/phase"
uptime=$(cut -d. -f1 "${MOCK_STATE_DIR}/uptime")
printf '%s.00 0.00\n' "$((uptime + 10))" >"${MOCK_STATE_DIR}/uptime"
EOF
chmod +x "${mock_bin}"/*

PATH="${mock_bin}:${PATH}" \
MOCK_STATE_DIR="${tmp_dir}" \
TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" \
TR_CONNECTIVITY_STATE_FILE="${state_file}" \
TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" \
TR_CONNECTIVITY_MAX_LOOPS=3 \
	"${utility}" run

status=$(TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" status)
assert_contains "${status}" '"running":true' 'monitor status'
assert_contains "${status}" '"observed_seconds":30' 'router-on denominator'
assert_contains "${status}" '"overall":{"link_up":1,"internet_up":1,"link_up_seconds":10,"disconnects":1,"reconnects":1,"internet_up_seconds":10,"internet_percent":33.33}' 'overall transition metrics'
assert_contains "${status}" '"wwan":{"link_up":1,"internet_up":1,"link_up_seconds":10,"disconnects":1,"reconnects":1,"internet_up_seconds":10,"internet_percent":33.33}' 'Wi-Fi transition metrics'
assert_contains "${status}" '"ethwan":{"link_up":0,"internet_up":0,"link_up_seconds":0,"disconnects":0,"reconnects":0,"internet_up_seconds":0,"internet_percent":0.00}' 'inactive Ethernet metrics'

TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" event invalid ifup
[[ -z $(find "${runtime_dir}/events" -type f -print -quit) ]] || fail 'invalid interface event was queued'
TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" event wwan ifdown
[[ -n $(find "${runtime_dir}/events" -type f -print -quit) ]] || fail 'valid interface event was not queued'

grep -Fq 'observed_seconds=30' "${state_file}" || fail 'shutdown checkpoint is missing accumulated time'
grep -Fq 'wwan_disconnects=1' "${state_file}" || fail 'shutdown checkpoint is missing disconnect count'

dns_runtime=${tmp_dir}/dns-failure-run
dns_state=${tmp_dir}/dns-failure-state/connectivity.state
mkdir -p "${dns_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/dns_fail"
PATH="${mock_bin}:${PATH}" \
MOCK_STATE_DIR="${tmp_dir}" \
TR_CONNECTIVITY_RUNTIME_DIR="${dns_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${dns_state}" \
TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" \
TR_CONNECTIVITY_MAX_LOOPS=1 \
	"${utility}" run
dns_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${dns_runtime}" "${utility}" status)
assert_contains "${dns_status}" '"wwan":{"link_up":1,"internet_up":0' 'DNS failure must fail internet verification'
rm -f "${tmp_dir}/dns_fail"

web_runtime=${tmp_dir}/web-failure-run
web_state=${tmp_dir}/web-failure-state/connectivity.state
mkdir -p "${web_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/web_fail"
PATH="${mock_bin}:${PATH}" \
MOCK_STATE_DIR="${tmp_dir}" \
TR_CONNECTIVITY_RUNTIME_DIR="${web_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${web_state}" \
TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" \
TR_CONNECTIVITY_MAX_LOOPS=1 \
	"${utility}" run
web_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${web_runtime}" "${utility}" status)
assert_contains "${web_status}" '"wwan":{"link_up":1,"internet_up":0' 'web failure must fail internet verification'
rm -f "${tmp_dir}/web_fail"

reset_runtime=${tmp_dir}/reset-run
reset_state=${tmp_dir}/reset-state/connectivity.state
mkdir -p "${reset_runtime}/events" "${reset_state%/*}"
printf '%s\n' \
	'period_started_at=1700000000' 'observed_seconds=90' 'last_probe_at=1700000050' \
	'overall_ever=1' 'overall_up_seconds=80' 'overall_disconnects=3' 'overall_reconnects=2' 'overall_internet_seconds=70' \
	'wwan_ever=1' 'wwan_up_seconds=80' 'wwan_disconnects=3' 'wwan_reconnects=2' 'wwan_internet_seconds=70' \
	'ethwan_ever=0' 'ethwan_up_seconds=0' 'ethwan_disconnects=0' 'ethwan_reconnects=0' 'ethwan_internet_seconds=0' >"${reset_state}"
touch "${reset_runtime}/reset.request"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${reset_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${reset_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
reset_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${reset_runtime}" "${utility}" status)
assert_contains "${reset_status}" '"observed_seconds":0' 'reset denominator'
assert_contains "${reset_status}" '"disconnects":0,"reconnects":0' 'reset event counts'

printf '%s\n' 'PASS: connectivity monitoring, probing, event counts, and persistence'
