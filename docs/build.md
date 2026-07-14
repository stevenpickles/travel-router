# Building

## Host requirements

Linux x86-64, Bash, GNU Make, GNU awk, curl, tar with Zstandard support, zstd, gzip, Git, sed, and sha256sum are required. ShellCheck is optional locally and required in CI. Docker or Podman is not needed.

```sh
./scripts/check-host.sh
make check
make image
```

`versions.env` is the sole release pin. `packages.txt` contains direct Image Builder arguments and `packages.manifest.lock` records the full resolved dependency set. Package feeds for a stable OpenWrt series can change; the build fails on any manifest drift instead of silently producing a different image. Updating the lock must be an explicit reviewed maintenance change.

The archive is retained under `cache/` only after its SHA-256 matches the pin. Image Builder still verifies signed OpenWrt APK repositories. `make clean` preserves downloads; `make distclean` removes them.

Output contains factory/sysupgrade SquashFS images, `SHA256SUMS`, a package manifest, the exact Image Builder command, and metadata with the Git commit/state, UTC timestamp, release, target, profile, and private-overlay state.

## Private overlay

The default build always uses only `files/`. `PRIVATE_OVERLAY=1` copies `private/files/` over it, so private paths win. `private/` and output are ignored by Git. Public CI cannot enable the overlay. Use obvious placeholders in `config/examples/`; never place a real secret in tracked files.

## Later release workflow

A future, separately reviewed workflow may build only from signed tags, verify a clean package lock, attach checksums/SBOM/provenance, require environment approval, and create a draft GitHub Release. Milestone 1 intentionally uploads short-lived CI artifacts only.
