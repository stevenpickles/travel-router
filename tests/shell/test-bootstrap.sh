#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

bootstrap=${ROOT}/files/etc/uci-defaults/90-travel-router
tmp_dir=$(mktemp -d)
trap 'rm -rf -- "${tmp_dir}"' EXIT
mock_bin=${tmp_dir}/bin
mock_initd=${tmp_dir}/init.d
mock_state=${tmp_dir}/state
mkdir -p "${mock_bin}" "${mock_initd}" "${mock_state}"

cat >"${mock_bin}/uci" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${MOCK_BOOTSTRAP_STATE}/uci.calls"
case "${2:-}:${3:-}" in
get:travelmate.global.trm_enabled)
	[ -s "${MOCK_BOOTSTRAP_STATE}/enabled" ] || exit 1
	cat "${MOCK_BOOTSTRAP_STATE}/enabled"
	;;
get:travelmate.global.trm_iface)
	[ -s "${MOCK_BOOTSTRAP_STATE}/iface" ] || exit 1
	cat "${MOCK_BOOTSTRAP_STATE}/iface"
	;;
set:travelmate.global.trm_enabled=*)
	printf '%s\n' "${3#*=}" >"${MOCK_BOOTSTRAP_STATE}/enabled"
	;;
set:travelmate.global.trm_iface=*)
	printf '%s\n' "${3#*=}" >"${MOCK_BOOTSTRAP_STATE}/iface"
	;;
commit:travelmate) ;;
*) exit 1 ;;
esac
EOF

cat >"${mock_bin}/logger" <<'EOF'
#!/bin/sh
exit 0
EOF

cat >"${mock_initd}/mock-service" <<'EOF'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "${1:-}" >>"${MOCK_BOOTSTRAP_STATE}/service.calls"
EOF

chmod +x "${mock_bin}/uci" "${mock_bin}/logger" "${mock_initd}/mock-service"
for service in travelmate travel-router-connectivity uhttpd dropbear; do
	ln -s mock-service "${mock_initd}/${service}"
done

run_bootstrap() {
	PATH="${mock_bin}:${PATH}" MOCK_BOOTSTRAP_STATE="${mock_state}" \
		TR_BOOTSTRAP_INITD_DIR="${mock_initd}" "${bootstrap}"
}

rm -f "${mock_state}/enabled" "${mock_state}/iface"
: >"${mock_state}/uci.calls"
: >"${mock_state}/service.calls"
run_bootstrap
assert_eq 0 "$(cat "${mock_state}/enabled")" 'fresh install Travelmate state'
assert_eq wwan "$(cat "${mock_state}/iface")" 'fresh install Travelmate interface'
grep -Fq -- '-q commit travelmate' "${mock_state}/uci.calls" || fail 'fresh Travelmate defaults were not committed'
grep -Fq 'travelmate disable' "${mock_state}/service.calls" || fail 'fresh Travelmate service was not disabled'

printf '1\n' >"${mock_state}/enabled"
printf 'hotel_wan\n' >"${mock_state}/iface"
: >"${mock_state}/uci.calls"
: >"${mock_state}/service.calls"
run_bootstrap
assert_eq 1 "$(cat "${mock_state}/enabled")" 'preserved Travelmate enabled state'
assert_eq hotel_wan "$(cat "${mock_state}/iface")" 'preserved Travelmate interface'
if grep -Fq -- '-q set travelmate.' "${mock_state}/uci.calls"; then
	fail 'existing Travelmate configuration was overwritten'
fi
grep -Fq 'travelmate enable' "${mock_state}/service.calls" || fail 'preserved Travelmate service was not re-enabled'
if grep -Fq 'travelmate disable' "${mock_state}/service.calls"; then
	fail 'preserved Travelmate service was disabled'
fi

printf '0\n' >"${mock_state}/enabled"
printf 'wwan\n' >"${mock_state}/iface"
: >"${mock_state}/uci.calls"
: >"${mock_state}/service.calls"
run_bootstrap
grep -Fq 'travelmate disable' "${mock_state}/service.calls" || fail 'preserved disabled Travelmate service was enabled'

for service in travel-router-connectivity uhttpd dropbear; do
	grep -Fq "${service} enable" "${mock_state}/service.calls" || fail "${service} bootstrap enablement is missing"
done

printf '%s\n' 'PASS: bootstrap preserves Travelmate state and applies safe first-install defaults'
