#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# shellcheck source=assert.sh
source "${ROOT}/tests/shell/assert.sh"

build=${ROOT}/.github/workflows/build.yml
release=${ROOT}/.github/workflows/release.yml

[[ -s "${build}" ]] || fail 'branch build workflow is missing'
[[ -s "${release}" ]] || fail 'release workflow is missing'

[[ $(grep -Fc 'branches: [dev, main]' "${build}") -eq 2 ]] ||
  fail 'branch workflow must limit pull requests and pushes to dev and main'
grep -Fq -- "- 'revision-*'" "${release}" || fail 'release workflow tag trigger is missing'
grep -Fq '^revision-[1-9][0-9]*$' "${release}" || fail 'release tag format guard is missing'
grep -Fq 'git merge-base --is-ancestor' "${release}" || fail 'release main-ancestry guard is missing'
grep -Fq -- '--verify-tag' "${release}" || fail 'release publication must verify the pushed tag'

if grep -Fq 'workflow_dispatch:' "${release}"; then
  fail 'release workflow must not permit manual publication'
fi

publish_block=$(sed -n '/^  publish:/,$p' "${release}")
assert_contains "${publish_block}" 'contents: write' 'publish job lacks release permission'
assert_contains "${publish_block}" 'needs: validate-and-build' 'publish job does not require a successful build'
if grep -Eq 'actions/checkout|make (check|image)' <<<"${publish_block}"; then
  fail 'write-capable publish job must not check out or execute repository code'
fi

if grep -REn '^[[:space:]]*uses:[[:space:]]+[^@[:space:]]+@(v[0-9]|main|master)([[:space:]]|$)' \
  "${ROOT}/.github/workflows"; then
  fail 'workflow action is not pinned to an immutable commit SHA'
fi

printf '%s\n' 'PASS: branch builds and tag-only release policy'
