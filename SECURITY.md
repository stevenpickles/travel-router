# Security Policy

## Reporting a vulnerability

Do not open a public issue containing credentials, private network details, or an exploitable zero-day. Use GitHub's private vulnerability reporting feature when enabled. Otherwise contact the repository owner privately through the address published in the GitHub profile.

Include the affected commit, OpenWrt version, reproduction steps, impact, and whether the report concerns this project or an upstream OpenWrt package. Upstream vulnerabilities should also follow OpenWrt's security reporting process.

## Supported versions

This pre-release project supports only the OpenWrt version pinned in `versions.env`. Review OpenWrt security releases regularly and update the Image Builder checksum and package manifest in a dedicated, reviewed change.

Never submit real Wi-Fi passwords, root passwords, private keys, tokens, discovery output containing sensitive SSIDs, or private-overlay contents.
