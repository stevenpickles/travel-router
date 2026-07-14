#!/bin/sh
set -u

WWAN_INTERFACE='wwan'
PORTAL_DOMAINS='secure-login.attwifi.com login-dis-cluster.attwifi.com'
STATUS_FILE=''

section() {
	printf '\n===== %s =====\n' "$1"
}

die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

cleanup() {
	[ -z "${STATUS_FILE}" ] || rm -f "${STATUS_FILE}"
}

trap cleanup EXIT
trap 'cleanup; exit 1' HUP INT TERM

require_command() {
	command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

load_status() {
	[ -z "${STATUS_FILE}" ] || rm -f "${STATUS_FILE}"
	STATUS_FILE=$(mktemp /tmp/attwifi-ifstatus.XXXXXX) || die 'cannot create status file'
	ifstatus "${WWAN_INTERFACE}" >"${STATUS_FILE}" 2>/dev/null ||
		die "cannot read interface status: ${WWAN_INTERFACE}"
}

status_value() {
	jsonfilter -i "${STATUS_FILE}" -e "$1" 2>/dev/null || true
}

lookup() {
	name=$1
	server=$2
	lookup_file=$(mktemp /tmp/attwifi-nslookup.XXXXXX) || return 1
	printf '\\n-- %s via %s --\\n' "${name}" "${server}"
	if command -v timeout >/dev/null 2>&1; then
		timeout 8 nslookup "${name}" "${server}" >"${lookup_file}" 2>&1 || true
	else
		nslookup "${name}" "${server}" >"${lookup_file}" 2>&1 || true
	fi
	cat "${lookup_file}"
	if grep -q '^Name:' "${lookup_file}"; then
		rm -f "${lookup_file}"
		return 0
	fi
	rm -f "${lookup_file}"
	return 1
}

append_server() {
	server=$1
	[ -n "${server}" ] || return 0
	case " ${SERVERS} " in
	*" ${server} "*) ;;
	*) SERVERS="${SERVERS} ${server}" ;;
	esac
}

build_server_list() {
	SERVERS=''
	for server in $(status_value '@["dns-server"][*]'); do
		append_server "${server}"
	done

	device=$(status_value '@.l3_device')
	if [ -n "${device}" ]; then
		gateway=$(ip -4 route show default dev "${device}" 2>/dev/null |
			awk '/^default / { print $3; exit }')
	else
		gateway=$(ip -4 route show default 2>/dev/null |
			awk '/^default / { print $3; exit }')
	fi
	append_server "${gateway}"
	append_server "$(status_value '@.data.dhcpserver')"
}

test_portal_with_server() {
	server=$1
	result=1
	for domain in ${PORTAL_DOMAINS}; do
		if lookup "${domain}" "${server}"; then
			result=0
		fi
	done
	return "${result}"
}

test_all_upstream_servers() {
	result=1
	for server in ${SERVERS}; do
		if test_portal_with_server "${server}"; then
			result=0
		fi
		lookup example.com "${server}" || true
	done
	return "${result}"
}

add_exceptions() {
	for domain in ${PORTAL_DOMAINS}; do
		uci -q del_list "dhcp.@dnsmasq[0].rebind_domain=${domain}" || true
		uci add_list "dhcp.@dnsmasq[0].rebind_domain=${domain}" ||
			die "cannot add rebind exception: ${domain}"
	done
	uci commit dhcp || die 'cannot commit dhcp configuration'
}

remove_exceptions() {
	for domain in ${PORTAL_DOMAINS}; do
		uci -q del_list "dhcp.@dnsmasq[0].rebind_domain=${domain}" || true
	done
	uci commit dhcp || die 'cannot commit dhcp configuration'
	/etc/init.d/dnsmasq restart || die 'dnsmasq restart failed'
	printf '%s\n' 'AT&T captive-portal rebind exceptions removed.'
}

for command_name in uci ifstatus jsonfilter ip awk nslookup mktemp; do
	require_command "${command_name}"
done

[ "$(id -u)" = '0' ] || die 'run this script as root on OpenWrt'

case "${1:-}" in
--remove)
	remove_exceptions
	exit 0
	;;
''|--recover) ;;
*) die 'usage: attwifi-captive-dns-recovery.sh [--recover|--remove]' ;;
esac

section 'Safety and scope'
cat <<'EOF'
This script adds two exact AT&T captive-portal DNS rebind exceptions. It does
not disable global rebind protection, bypass TLS validation, change wireless
credentials, or enable Travelmate. If no resolver answers, it renews wwan once;
LAN management remains available but the upstream connection will briefly drop.
EOF

section 'Clock'
date -u || true

section 'Backup'
umask 077
backup="/root/dhcp.before-attwifi.$(date -u '+%Y%m%dT%H%M%SZ')"
cp /etc/config/dhcp "${backup}" || die 'cannot back up /etc/config/dhcp'
printf 'saved: %s\n' "${backup}"

section 'Current WWAN state'
load_status
printf 'up: %s\n' "$(status_value '@.up')"
printf 'device: %s\n' "$(status_value '@.l3_device')"
printf 'IPv4: %s\n' "$(status_value '@["ipv4-address"][0].address')"
printf 'DHCP server: %s\n' "$(status_value '@.data.dhcpserver')"
printf 'DNS servers: %s\n' "$(status_value '@["dns-server"][*]')"

device=$(status_value '@.l3_device')
if [ -n "${device}" ] && command -v iw >/dev/null 2>&1; then
	iw dev "${device}" link 2>&1 || true
fi

section 'Install narrow portal exceptions'
add_exceptions
uci show 'dhcp.@dnsmasq[0]' 2>/dev/null | grep 'rebind_domain' || true
/etc/init.d/dnsmasq restart || die 'dnsmasq restart failed'

section 'Local dnsmasq portal lookup'
local_ok=1
if test_portal_with_server 127.0.0.1; then
	local_ok=0
fi
lookup example.com 127.0.0.1 || true

if [ "${local_ok}" -ne 0 ]; then
	section 'Direct resolver tests'
	build_server_list
	printf 'candidate resolvers:%s\n' "${SERVERS:- (none)}"
	upstream_ok=1
	if [ -n "${SERVERS}" ] && test_all_upstream_servers; then
		upstream_ok=0
	fi

	if [ "${upstream_ok}" -ne 0 ]; then
		section 'Renew WWAN once'
		ifdown "${WWAN_INTERFACE}" || true
		sleep 3
		ifup "${WWAN_INTERFACE}" || true

		wait_count=0
		while [ "${wait_count}" -lt 20 ]; do
			sleep 1
			load_status
			[ "$(status_value '@.up')" = 'true' ] && break
			wait_count=$((wait_count + 1))
		done
		printf 'wwan up after renewal: %s\n' "$(status_value '@.up')"
		printf 'IPv4 after renewal: %s\n' "$(status_value '@["ipv4-address"][0].address')"
		printf 'DNS after renewal: %s\n' "$(status_value '@["dns-server"][*]')"
		/etc/init.d/dnsmasq restart || true
	fi

	section 'Post-recovery local lookups'
	test_portal_with_server 127.0.0.1 || true
	lookup example.com 127.0.0.1 || true
fi

section 'Relevant recent logs'
logread 2>&1 |
	grep -Ei 'dnsmasq|rebind|wwan|udhcpc|attwifi|resolve' |
	tail -n 120 || true

section 'Next steps'
cat <<'EOF'
If either AT&T hostname now resolves, flush the client DNS cache, open a private
browser window, and visit http://example.com/ to trigger the portal. Do not
bypass an invalid HTTPS certificate. After leaving this network, run:

  /tmp/attwifi-captive-dns-recovery.sh --remove

If all direct and local lookups still time out, the captive network is not
answering DNS for this station; preserve this report for hotel network support.
EOF
