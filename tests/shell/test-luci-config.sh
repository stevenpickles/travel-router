#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
uhttpd=${ROOT}/files/etc/config/uhttpd

grep -Fq "list listen_https '0.0.0.0:443'" "${uhttpd}"
grep -Fq "option redirect_https '1'" "${uhttpd}"
grep -Fq "list ucode_prefix '/cgi-bin/luci=/usr/share/ucode/luci/uhttpd.uc'" "${uhttpd}"
if grep -Fq 'lua_prefix' "${uhttpd}"; then
  printf '%s\n' 'FAIL: obsolete Lua LuCI handler found' >&2
  exit 1
fi

printf '%s\n' 'PASS: LuCI HTTPS and OpenWrt 25.12 ucode handler configuration'
