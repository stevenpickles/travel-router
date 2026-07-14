#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_eq() {
  local expected=$1 actual=$2 message=${3:-values differ}
  [[ "${expected}" == "${actual}" ]] || fail "${message}: expected '${expected}', got '${actual}'"
}

assert_contains() {
  local haystack=$1 needle=$2 message=${3:-missing expected text}
  [[ "${haystack}" == *"${needle}"* ]] || fail "${message}: '${needle}'"
}
