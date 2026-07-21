#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

config=${ROOT}/files/etc/config/travel_router
bootstrap=${ROOT}/files/etc/uci-defaults/90-travel-router
service=${ROOT}/files/etc/init.d/travel-router-connectivity
hotplug=${ROOT}/files/etc/hotplug.d/iface/90-travel-router-connectivity
keep=${ROOT}/files/lib/upgrade/keep.d/travel-router-connectivity
view=${ROOT}/files/www/luci-static/resources/view/status/include/35_connectivity.js
acl=${ROOT}/files/usr/share/rpcd/acl.d/travel-router-connectivity.json

for required in "${service}" "${hotplug}" "${keep}" "${view}" "${acl}"; do
	[[ -s "${required}" ]] || fail "connectivity integration file is missing: ${required}"
done
connectivity_block=$(sed -n "/config connectivity 'connectivity'/,/^$/p" "${config}")
assert_contains "${connectivity_block}" "option interval '60'" '60-second probe interval is missing'
assert_contains "${connectivity_block}" "option checkpoint_interval '3600'" 'hourly persistence checkpoint is missing'
assert_contains "${connectivity_block}" "option web_success_threshold '2'" 'web probe quorum is missing'
assert_contains "${connectivity_block}" "option ip_success_threshold '2'" 'fixed-IP probe quorum is missing'
for endpoint in connectivitycheck.gstatic.com www.msftconnecttest.com detectportal.firefox.com; do
	assert_contains "${connectivity_block}" "${endpoint}" "web probe endpoint is missing: ${endpoint}"
done
for address in 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4; do
	assert_contains "${connectivity_block}" "list ip_probe '${address}'" "fixed-IP probe is missing: ${address}"
done
assert_contains "${connectivity_block}" "list interface 'wwan'" 'wwan is not monitored'
assert_contains "${connectivity_block}" "list interface 'ethwan'" 'ethwan is not monitored'
grep -Fq 'travel-router-connectivity" enable' "${bootstrap}" || fail 'connectivity service is not enabled at first boot'
grep -Fq 'procd_set_param respawn' "${service}" || fail 'connectivity service is not supervised'
grep -Fq '/etc/travel-router/connectivity.state' "${keep}" || fail 'statistics are not preserved through sysupgrade'
grep -Fq '/etc/travel-router/connectivity.history' "${keep}" || fail 'outage history is not preserved through sysupgrade'
grep -Fq '/etc/travel-router/connectivity.window' "${keep}" || fail 'rolling metrics are not preserved through sysupgrade'
grep -Fq '/etc/travel-router/connectivity.routes' "${keep}" || fail 'route history is not preserved through sysupgrade'
grep -Fq "'require baseclass'" "${view}" || fail 'LuCI overview include is malformed'
grep -Fq "fs.exec('/usr/sbin/travel-router-connectivity', [ 'status' ])" "${view}" || fail 'LuCI status command is missing'
grep -Fq "fs.exec('/usr/sbin/travel-router-connectivity', [ 'reset' ])" "${view}" || fail 'LuCI reset command is missing'
grep -Fq 'function reasonLabel(reason)' "${view}" || fail 'LuCI failure reason labels are missing'
grep -Fq 'dns_failed_ip_reachable' "${view}" || fail 'LuCI DNS-independent reachability reason is missing'
grep -Fq 'function probeEvidenceText(stats, policy)' "${view}" || fail 'LuCI multi-target probe evidence is missing'
grep -Fq "_('Degraded')" "${view}" || fail 'LuCI degraded reachability state is missing'
grep -Fq 'stats.current_link_seconds' "${view}" || fail 'LuCI current connection duration is missing'
grep -Fq 'function probeIsStale(data)' "${view}" || fail 'LuCI stale-probe handling is missing'
grep -Fq 'function summaryCard(title, value, detail)' "${view}" || fail 'LuCI health summary cards are missing'
grep -Fq 'function timelineView(data)' "${view}" || fail 'LuCI health timeline is missing'
grep -Fq 'var offline = observed - online' "${view}" || fail 'LuCI timeline does not represent proportional outage time'
grep -Fq "_('Intermittent router-wide outage')" "${view}" || fail 'LuCI timeline does not distinguish partial-bucket outages'
grep -Fq "_('View accessible timeline details')" "${view}" || fail 'LuCI accessible timeline detail table is missing'
grep -Fq 'overall.internet_24h_percent' "${view}" || fail 'LuCI rolling availability summary is missing'
grep -Fq 'data.coverage_sufficient' "${view}" || fail 'LuCI observation coverage handling is missing'
grep -Fq 'routing.active_uplink' "${view}" || fail 'LuCI active-route status is missing'
grep -Fq 'Per-uplink availability is verified-internet time' "${view}" || fail 'LuCI availability denominator explanation is missing'
grep -Fq "_('Current connection')" "${view}" || fail 'LuCI current link session summary is missing'
grep -Fq "_('Total connected · since reset')" "${view}" || fail 'LuCI total connection uptime summary is missing'
grep -Fq "_('Disconnects / reconnects · since reset')" "${view}" || fail 'LuCI transition count summary is missing'
grep -Fq 'function groupIncidents(outages)' "${view}" || fail 'LuCI incident grouping is missing'
grep -Fq 'incident.service_impact' "${view}" || fail 'LuCI incident impact classification is missing'
grep -Fq 'function activeIncidentView(data, stale, labels)' "${view}" || fail 'LuCI active incident presentation is missing'
grep -Fq "_('Internet outage in progress · %s')" "${view}" || fail 'LuCI active service outage warning is missing'
grep -Fq "_('Uplink disruption in progress · %s')" "${view}" || fail 'LuCI active uplink warning is missing'
grep -Fq "_('Active internet path needs attention')" "${view}" || fail 'LuCI unverified active-route warning is missing'
grep -Fq 'data.route_changes' "${view}" || fail 'LuCI route history is missing'
grep -Fq "_('Route change')" "${view}" || fail 'LuCI route changes are not presented as activity'
grep -Fq 'grid-template-columns:repeat(auto-fit' "${view}" || fail 'LuCI responsive uplink cards are missing'
grep -Fq "_('Recent connectivity activity')" "${view}" || fail 'LuCI connectivity activity history is missing'
grep -Fq '"/usr/sbin/travel-router-connectivity status": [ "exec" ]' "${acl}" || fail 'status ACL is missing'
grep -Fq '"/usr/sbin/travel-router-connectivity reset": [ "exec" ]' "${acl}" || fail 'reset ACL is missing'
if grep -Fq '"/usr/sbin/travel-router-connectivity *"' "${acl}"; then
	fail 'connectivity ACL grants wildcard command execution'
fi

printf '%s\n' 'PASS: connectivity service, LuCI dashboard, ACL, and persistence configuration'
