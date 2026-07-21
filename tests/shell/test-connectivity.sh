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
if [ -f "${MOCK_STATE_DIR}/invalid_config" ]; then
	case "${3:-}" in
	travel_router.connectivity.web_success_threshold) echo 9; exit 0 ;;
	travel_router.connectivity.ip_success_threshold) echo 0; exit 0 ;;
	travel_router.connectivity.web_probe) echo 'invalid-probe'; exit 0 ;;
	travel_router.connectivity.ip_probe) echo '999.1.1.1 invalid'; exit 0 ;;
	esac
fi
case "${3:-}" in
travel_router.connectivity.interval) echo 10 ;;
travel_router.connectivity.timeout) echo 1 ;;
travel_router.connectivity.checkpoint_interval) echo 300 ;;
travel_router.connectivity.web_success_threshold) echo 2 ;;
travel_router.connectivity.ip_success_threshold) echo 2 ;;
travel_router.connectivity.web_probe) echo '204|-|http://connectivitycheck.gstatic.com/generate_204 200|Microsoft~Connect~Test|http://www.msftconnecttest.com/connecttest.txt 200|success|http://detectportal.firefox.com/success.txt' ;;
travel_router.connectivity.ip_probe) echo '1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4' ;;
travel_router.connectivity.interface) echo 'wwan ethwan' ;;
esac
EOF

cat >"${mock_bin}/ifstatus" <<'EOF'
#!/bin/sh
phase=$(sed -n '1p' "${MOCK_STATE_DIR}/phase")
case "$1:${phase}" in
wwan:1) up=false ;;
wwan:*) up=true ;;
ethwan:*) if [ -f "${MOCK_STATE_DIR}/ethwan_up" ]; then up=true; else up=false; fi ;;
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
output=/dev/null
url=''
while [ "$#" -gt 0 ]; do
	case "$1" in
	--output) output=$2; shift 2 ;;
	http://*|https://*) url=$1; shift ;;
	*) shift ;;
	esac
done
: >"${output}"
[ ! -f "${MOCK_STATE_DIR}/dns_fail" ] || exit 6
[ ! -f "${MOCK_STATE_DIR}/web_fail" ] || exit 1
[ ! -f "${MOCK_STATE_DIR}/google_fail" ] || { case "${url}" in *connectivitycheck.gstatic.com*) exit 1 ;; esac; }
if [ -f "${MOCK_STATE_DIR}/captive_portal" ]; then
	printf 'Sign in' >"${output}"
	printf '200'
	exit 0
fi
case "${url}" in
*connectivitycheck.gstatic.com*) printf '204' ;;
*msftconnecttest.com*) printf 'Microsoft Connect Test' >"${output}"; printf '200' ;;
*detectportal.firefox.com*) printf 'success' >"${output}"; printf '200' ;;
*) exit 1 ;;
esac
EOF

cat >"${mock_bin}/ping" <<'EOF'
#!/bin/sh
[ ! -f "${MOCK_STATE_DIR}/ip_fail" ]
EOF

cat >"${mock_bin}/logger" <<'EOF'
#!/bin/sh
exit 0
EOF

cat >"${mock_bin}/ip" <<'EOF'
#!/bin/sh
device=wwan0
[ ! -f "${MOCK_STATE_DIR}/route_change" ] || {
	phase=$(sed -n '1p' "${MOCK_STATE_DIR}/phase")
	[ "${phase}" -lt 1 ] || device=ethwan0
}
[ ! -s "${MOCK_STATE_DIR}/active_device" ] || device=$(sed -n '1p' "${MOCK_STATE_DIR}/active_device")
printf 'default via 192.0.2.1 dev %s metric 10\n' "${device}"
EOF

cat >"${mock_bin}/date" <<'EOF'
#!/bin/sh
uptime=$(cut -d. -f1 "${MOCK_STATE_DIR}/uptime")
printf '%s\n' "$((1700000000 + uptime))"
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
TR_CONNECTIVITY_MAX_LOOPS=4 \
	"${utility}" run

status=$(TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" status)
assert_contains "${status}" '"running":true' 'monitor status'
assert_contains "${status}" '"observed_seconds":40' 'router-on denominator'
assert_contains "${status}" '"probe_age_seconds":0,"probe_stale_after_seconds":21,"probe_stale":false,"rolling_window_seconds":86400' 'probe freshness contract'
assert_contains "${status}" '"coverage_24h_seconds":40,"coverage_24h_percent":0.04,"coverage_sufficient":false' 'partial observation coverage'
assert_contains "${status}" '"probe_policy":{"web_success_threshold":2,"web_total":3,"ip_success_threshold":2,"ip_total":4}' 'probe quorum policy'
assert_contains "${status}" '"routing":{"active_uplink":"wwan","active_device":"wwan0","active_internet_up":true,"backup_uplink":"ethwan","backup_internet_up":false,"online_uplinks":1,"redundancy_verified":false,"changes_since_reset":0,"last_changed_at":0},"route_changes":[]' 'active route without verified backup'
assert_contains "${status}" '"overall":{"link_up":1,"internet_up":1,"failure_reason":"none","link_up_seconds":20,"current_link_seconds":10,"current_internet_seconds":10,"disconnects":1,"reconnects":1,"last_disconnect_at":1700000020,"last_reconnect_at":1700000030' 'overall transition and current-session metrics'
assert_contains "${status}" '"internet_up_seconds":20,"internet_percent":50.00,"percentage_basis":"router_time"' 'overall router-time availability'
assert_contains "${status}" '"observed_24h_seconds":40,"internet_24h_seconds":20,"internet_24h_percent":50.00,"outages_24h":1' 'overall rolling service-impact metrics'
assert_contains "${status}" '"wwan":{"link_up":1,"internet_up":1,"failure_reason":"none","link_up_seconds":20,"current_link_seconds":10,"current_internet_seconds":10' 'Wi-Fi current-session metrics'
assert_contains "${status}" '"internet_up_seconds":20,"internet_percent":100.00,"percentage_basis":"link_time"' 'Wi-Fi link-time availability'
assert_contains "${status}" '"observed_24h_seconds":20,"internet_24h_seconds":20,"internet_24h_percent":100.00,"outages_24h":1' 'Wi-Fi rolling link-time metrics'
assert_contains "${status}" '"ethwan":{"link_up":0,"internet_up":0,"failure_reason":"link_down","link_up_seconds":0,"current_link_seconds":0,"current_internet_seconds":0' 'inactive Ethernet state'
assert_contains "${status}" '"internet_percent":null,"percentage_basis":"link_time"' 'never-linked Ethernet percentage'
assert_contains "${status}" '"internet_24h_percent":null,"outages_24h":0' 'never-linked Ethernet rolling percentage'
assert_contains "${status}" '"probe_evidence":{"web_successes":3,"web_total":3,"web_verified":true,"ip_successes":4,"ip_total":4,"ip_reachable":true}' 'multi-target probe evidence'
assert_contains "${status}" '"outages":[{"scope":"overall","service_impact":true,"started_at":1700000020,"ended_at":1700000030,"duration_seconds":10,"reason":"link_down"},{"scope":"wwan","service_impact":false,"started_at":1700000020,"ended_at":1700000030,"duration_seconds":10,"reason":"link_down"}]' 'outage service-impact classification'
assert_contains "${status}" '"timeline":[{"started_at":1699999200,"observed_seconds":40,"internet_seconds":20,"outages":1,"wwan":{"link_seconds":20,"internet_seconds":20,"outages":1},"ethwan":{"link_seconds":0,"internet_seconds":0,"outages":0}}]' 'rolling timeline contract'

TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" event invalid ifup
[[ -z $(find "${runtime_dir}/events" -type f -print -quit) ]] || fail 'invalid interface event was queued'
TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" event wwan ifdown
[[ -n $(find "${runtime_dir}/events" -type f -print -quit) ]] || fail 'valid interface event was not queued'
find "${runtime_dir}/events" -type f -delete

grep -Fq 'observed_seconds=40' "${state_file}" || fail 'shutdown checkpoint is missing accumulated time'
grep -Fq 'wwan_disconnects=1' "${state_file}" || fail 'shutdown checkpoint is missing disconnect count'
grep -Fq $'overall\t1700000020\t1700000030\t10\tlink_down' "${state_file%/*}/connectivity.history" || fail 'shutdown checkpoint is missing outage history'
grep -Fq $'1699999200\t40\t20\t1\t20\t20\t1\t0\t0\t0' "${state_file%/*}/connectivity.window" || fail 'shutdown checkpoint is missing rolling metrics'

printf '100.00 0.00\n' >"${tmp_dir}/uptime"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" \
TR_CONNECTIVITY_STATE_FILE="${state_file}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
restart_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${runtime_dir}" "${utility}" status)
assert_contains "${restart_status}" '"current_link_seconds":70' 'current connection duration after service restart'
assert_contains "${restart_status}" '"current_internet_seconds":70' 'verified connection duration after service restart'
assert_contains "${restart_status}" '"observed_seconds":40' 'service restart must not double-count router time'
assert_contains "${restart_status}" '"coverage_24h_seconds":40' 'monitor downtime must remain unobserved'

redundant_runtime=${tmp_dir}/redundant-run
redundant_state=${tmp_dir}/redundant-state/connectivity.state
mkdir -p "${redundant_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
printf 'ethwan0\n' >"${tmp_dir}/active_device"
touch "${tmp_dir}/ethwan_up"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${redundant_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${redundant_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
redundant_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${redundant_runtime}" "${utility}" status)
assert_contains "${redundant_status}" '"routing":{"active_uplink":"ethwan","active_device":"ethwan0","active_internet_up":true,"backup_uplink":"wwan","backup_internet_up":true,"online_uplinks":2,"redundancy_verified":true,"changes_since_reset":0,"last_changed_at":0}' 'active route with verified backup'
rm -f "${tmp_dir}/active_device" "${tmp_dir}/ethwan_up"

quorum_runtime=${tmp_dir}/quorum-run
quorum_state=${tmp_dir}/quorum-state/connectivity.state
mkdir -p "${quorum_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/google_fail"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${quorum_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${quorum_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
quorum_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${quorum_runtime}" "${utility}" status)
assert_contains "${quorum_status}" '"wwan":{"link_up":1,"internet_up":1' 'two-of-three hostname quorum'
assert_contains "${quorum_status}" '"web_successes":2,"web_total":3,"web_verified":true' 'partial hostname quorum evidence'
rm -f "${tmp_dir}/google_fail"

fallback_runtime=${tmp_dir}/fallback-config-run
fallback_state=${tmp_dir}/fallback-config-state/connectivity.state
mkdir -p "${fallback_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/invalid_config"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${fallback_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${fallback_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
fallback_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${fallback_runtime}" "${utility}" status)
assert_contains "${fallback_status}" '"probe_policy":{"web_success_threshold":2,"web_total":3,"ip_success_threshold":2,"ip_total":4}' 'safe probe configuration fallback'
assert_contains "${fallback_status}" '"wwan":{"link_up":1,"internet_up":1' 'fallback targets remain usable'
rm -f "${tmp_dir}/invalid_config"

route_runtime=${tmp_dir}/route-change-run
route_state=${tmp_dir}/route-change-state/connectivity.state
mkdir -p "${route_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/ethwan_up" "${tmp_dir}/route_change"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${route_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${route_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=2 "${utility}" run
route_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${route_runtime}" "${utility}" status)
assert_contains "${route_status}" '"active_uplink":"ethwan","active_device":"ethwan0"' 'route change active uplink'
assert_contains "${route_status}" '"changes_since_reset":1,"last_changed_at":1700000020},"route_changes":[{"changed_at":1700000020,"from":"wwan","to":"ethwan"}]' 'route change status contract'
grep -Fq $'1700000020\twwan\tethwan' "${route_state%/*}/connectivity.routes" || fail 'shutdown checkpoint is missing route history'
rm -f "${tmp_dir}/ethwan_up" "${tmp_dir}/route_change"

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
assert_contains "${dns_status}" '"failure_reason":"dns_failed_ip_reachable"' 'DNS failure with independent IP reachability'
assert_contains "${dns_status}" '"web_successes":0,"web_total":3,"web_verified":false,"ip_successes":4,"ip_total":4,"ip_reachable":true' 'DNS-independent reachability evidence'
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
assert_contains "${web_status}" '"failure_reason":"web_failed_ip_reachable"' 'web failure with independent IP reachability'
rm -f "${tmp_dir}/web_fail"

unreachable_runtime=${tmp_dir}/unreachable-run
unreachable_state=${tmp_dir}/unreachable-state/connectivity.state
mkdir -p "${unreachable_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/dns_fail" "${tmp_dir}/ip_fail"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${unreachable_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${unreachable_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
unreachable_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${unreachable_runtime}" "${utility}" status)
assert_contains "${unreachable_status}" '"failure_reason":"dns_failed"' 'DNS failure without IP reachability'
assert_contains "${unreachable_status}" '"ip_successes":0,"ip_total":4,"ip_reachable":false' 'failed fixed-IP evidence'
rm -f "${tmp_dir}/dns_fail" "${tmp_dir}/ip_fail"

captive_runtime=${tmp_dir}/captive-run
captive_state=${tmp_dir}/captive-state/connectivity.state
mkdir -p "${captive_runtime}"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
touch "${tmp_dir}/captive_portal"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${captive_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${captive_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
captive_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${captive_runtime}" "${utility}" status)
assert_contains "${captive_status}" '"failure_reason":"captive_portal"' 'captive portal failure reason'
rm -f "${tmp_dir}/captive_portal"

bounded_runtime=${tmp_dir}/bounded-history-run
bounded_state=${tmp_dir}/bounded-history-state/connectivity.state
mkdir -p "${bounded_runtime}" "${bounded_state%/*}"
for index in $(seq 1 25); do
	printf 'wwan\t%s\t%s\t1\tweb_failed\n' "$((1700000000 + index))" "$((1700000001 + index))"
done >"${bounded_state%/*}/connectivity.history"
for index in $(seq 0 99); do
	printf '%s\t1\t1\t0\t1\t1\t0\t0\t0\t0\n' "$((1700100000 - index * 900))"
done >"${bounded_state%/*}/connectivity.window"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${bounded_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${bounded_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
assert_eq 20 "$(wc -l <"${bounded_state%/*}/connectivity.history")" 'persistent outage history limit'
assert_eq 96 "$(wc -l <"${bounded_state%/*}/connectivity.window")" 'persistent rolling bucket limit'

window_runtime=${tmp_dir}/rolling-window-run
window_state=${tmp_dir}/rolling-window-state/connectivity.state
mkdir -p "${window_runtime}" "${window_state%/*}"
printf '%s\n' \
	$'1699999200\t100\t90\t2\t80\t70\t3\t0\t0\t0' \
	$'1699912800\t1000\t0\t9\t1000\t0\t9\t0\t0\t0' >"${window_state%/*}/connectivity.window"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${window_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${window_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
window_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${window_runtime}" "${utility}" status)
assert_contains "${window_status}" '"observed_24h_seconds":110,"internet_24h_seconds":90,"internet_24h_percent":81.81,"outages_24h":2' 'rolling window excludes expired router samples'
assert_contains "${window_status}" '"observed_24h_seconds":80,"internet_24h_seconds":70,"internet_24h_percent":87.50,"outages_24h":3' 'rolling window excludes expired uplink samples'
[[ "${window_status}" != *'"started_at":1699912800'* ]] || fail 'expired bucket leaked into timeline response'

coverage_runtime=${tmp_dir}/coverage-run
coverage_state=${tmp_dir}/coverage-state/connectivity.state
mkdir -p "${coverage_runtime}" "${coverage_state%/*}"
printf '1699999200\t3600\t3500\t0\t3600\t3500\t0\t0\t0\t0\n' >"${coverage_state%/*}/connectivity.window"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${coverage_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${coverage_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
coverage_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${coverage_runtime}" "${utility}" status)
assert_contains "${coverage_status}" '"coverage_24h_seconds":3610,"coverage_24h_percent":4.17,"coverage_sufficient":true' 'minimum observation coverage'

reset_runtime=${tmp_dir}/reset-run
reset_state=${tmp_dir}/reset-state/connectivity.state
mkdir -p "${reset_runtime}/events" "${reset_state%/*}"
printf '%s\n' \
	'period_started_at=1700000000' 'observed_seconds=90' 'last_probe_at=1700000050' \
	'overall_ever=1' 'overall_up_seconds=80' 'overall_disconnects=3' 'overall_reconnects=2' 'overall_internet_seconds=70' \
	'wwan_ever=1' 'wwan_up_seconds=80' 'wwan_disconnects=3' 'wwan_reconnects=2' 'wwan_internet_seconds=70' \
	'ethwan_ever=0' 'ethwan_up_seconds=0' 'ethwan_disconnects=0' 'ethwan_reconnects=0' 'ethwan_internet_seconds=0' >"${reset_state}"
touch "${reset_runtime}/reset.request"
printf 'overall\t1700000001\t1700000002\t1\tweb_failed\n' >"${reset_state%/*}/connectivity.history"
printf '1699999200\t90\t70\t3\t80\t70\t3\t0\t0\t0\n' >"${reset_state%/*}/connectivity.window"
printf '10.00 0.00\n' >"${tmp_dir}/uptime"
printf '0\n' >"${tmp_dir}/phase"
PATH="${mock_bin}:${PATH}" MOCK_STATE_DIR="${tmp_dir}" TR_CONNECTIVITY_RUNTIME_DIR="${reset_runtime}" \
TR_CONNECTIVITY_STATE_FILE="${reset_state}" TR_CONNECTIVITY_BOOT_ID_FILE="${tmp_dir}/boot_id" \
TR_CONNECTIVITY_UPTIME_FILE="${tmp_dir}/uptime" TR_CONNECTIVITY_MAX_LOOPS=1 "${utility}" run
reset_status=$(TR_CONNECTIVITY_RUNTIME_DIR="${reset_runtime}" "${utility}" status)
assert_contains "${reset_status}" '"observed_seconds":0' 'reset denominator'
assert_contains "${reset_status}" '"disconnects":0,"reconnects":0' 'reset event counts'
assert_contains "${reset_status}" '"outages":[]' 'reset outage history response'
[[ ! -s "${reset_state%/*}/connectivity.history" ]] || fail 'reset did not clear persistent outage history'
[[ ! -s "${reset_state%/*}/connectivity.window" ]] || fail 'reset did not clear persistent rolling metrics'
[[ ! -s "${reset_state%/*}/connectivity.routes" ]] || fail 'reset did not clear persistent route history'

printf '%s\n' 'PASS: connectivity monitoring, probing, event counts, and persistence'
