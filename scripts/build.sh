#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_versions

"${SCRIPT_DIR}/check-host.sh" >/dev/null
"${SCRIPT_DIR}/check-packages.sh"

overlay_dir="${BUILD_DIR}/overlay"
rm -rf -- "${BUILD_DIR}" "${OUTPUT_DIR}"
mkdir -p -- "${overlay_dir}" "${OUTPUT_DIR}"
cp -a -- "${PROJECT_ROOT}/files/." "${overlay_dir}/"

private_build=false
if [[ "${PRIVATE_OVERLAY:-0}" == '1' ]]; then
  [[ -d "${PROJECT_ROOT}/private/files" ]] || die 'PRIVATE_OVERLAY=1 but private/files does not exist'
  cp -a -- "${PROJECT_ROOT}/private/files/." "${overlay_dir}/"
  private_build=true
  note 'PRIVATE OVERLAY ENABLED: do not publish the resulting artifacts'
fi

# Git preserves only the executable bit. Normalize sensitive target modes after
# all overlays are merged so CI and local checkouts produce the same rootfs.
if [[ -d "${overlay_dir}/etc/config" ]]; then
  find "${overlay_dir}/etc/config" -type f -exec chmod 0600 {} +
fi
for executable_dir in "${overlay_dir}/etc/uci-defaults" "${overlay_dir}/usr/sbin"; do
  [[ ! -d "${executable_dir}" ]] || find "${executable_dir}" -type f -exec chmod 0755 {} +
done

find "${overlay_dir}" -exec touch -h -d "@${OPENWRT_SOURCE_DATE_EPOCH}" {} +
packages=$(package_arguments)
command_file="${OUTPUT_DIR}/imagebuilder-command.txt"
printf 'make -C %q image PROFILE=%q PACKAGES=%q FILES=%q\n' \
  "${IMAGEBUILDER_DIR}" "${OPENWRT_PROFILE}" "${packages}" "${overlay_dir}" >"${command_file}"

note "building OpenWrt ${OPENWRT_VERSION} profile ${OPENWRT_PROFILE}"
SOURCE_DATE_EPOCH="${OPENWRT_SOURCE_DATE_EPOCH}" \
  make -C "${IMAGEBUILDER_DIR}" image \
    PROFILE="${OPENWRT_PROFILE}" \
    PACKAGES="${packages}" \
    FILES="${overlay_dir}"

bin_dir="${IMAGEBUILDER_DIR}/bin/targets/${OPENWRT_TARGET}/${OPENWRT_SUBTARGET}"
shopt -s nullglob
images=("${bin_dir}"/*-rpi-4-squashfs-*.img.gz)
(( ${#images[@]} > 0 )) || die "no SquashFS Pi 4 images found in ${bin_dir}"
cp -a -- "${images[@]}" "${OUTPUT_DIR}/"
cp -- "${PROJECT_ROOT}/packages.manifest.lock" "${OUTPUT_DIR}/packages.manifest"

(
  cd -- "${OUTPUT_DIR}"
  sha256sum ./*.img.gz >SHA256SUMS
)

git_commit=$(git -C "${PROJECT_ROOT}" rev-parse HEAD 2>/dev/null || printf 'not-a-git-worktree')
git_state=clean
git -C "${PROJECT_ROOT}" diff --quiet --ignore-submodules HEAD -- 2>/dev/null || git_state=dirty
if [[ -n "$(git -C "${PROJECT_ROOT}" ls-files --others --exclude-standard 2>/dev/null)" ]]; then
  git_state=dirty
fi

cat >"${OUTPUT_DIR}/build-metadata.txt" <<EOF
openwrt_version=${OPENWRT_VERSION}
target=${OPENWRT_TARGET}/${OPENWRT_SUBTARGET}
profile=${OPENWRT_PROFILE}
imagebuilder_archive=${IMAGEBUILDER_ARCHIVE}
imagebuilder_sha256=${IMAGEBUILDER_SHA256}
source_date_epoch=${OPENWRT_SOURCE_DATE_EPOCH}
git_commit=${git_commit}
git_state=${git_state}
build_timestamp_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
private_overlay=${private_build}
EOF

note "artifacts written to ${OUTPUT_DIR}"
