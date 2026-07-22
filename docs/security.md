# Security Model

## Baseline

- No WAN LuCI or SSH firewall rule; Dropbear is bound to `lan`.
- LuCI redirects HTTP to HTTPS and generates its private key on the target.
- The public AP is disabled and contains no key. Upstream SSID/credentials are absent.
- The initial root account uses OpenWrt's local passwordless bootstrap. It is reachable only through trusted direct Ethernet and must receive a unique password immediately.
- Image Builder is fetched over HTTPS and checked against a pinned SHA-256. OpenWrt's signed APK repositories remain enabled.
- Public content is scanned for likely secrets; private overlays are ignored and require explicit build opt-in.
- CI has `contents: read`, receives no project secrets, and never uses `pull_request_target` or publishes releases.

## Hostile upstream threat model

Hotel Wi-Fi operators, captive portals, neighboring clients, and a malicious DHCP/DNS server are untrusted. firewall4 rejects unsolicited WAN input and forwarding, but the upstream can still observe timing and unencrypted traffic, manipulate DNS replies, block VPNs, and present deceptive portals. Validate portal domains and certificates. Prefer HTTPS or a separately reviewed VPN after connectivity is established.

DNS rebinding protection and local caching reduce some risks but do not make upstream DNS trustworthy. Captive-portal probes intentionally use HTTP so interception and replacement content remain detectable. By default, each linked uplink contacts Google, Microsoft, and Mozilla connectivity endpoints and sends ICMP echo requests to Cloudflare and Google public resolver addresses once per minute; these providers can observe the router's public source address and timing. Probe requests contain no configured credentials. Travelmate can reconnect to saved networks; review saved SSIDs and avoid auto-joining ambiguous names.

NAT does not protect clients from malicious content, compromised local peers, application vulnerabilities, tracking, or endpoint theft. Keep endpoints patched, use their local firewalls, encrypt sensitive traffic, and isolate high-risk devices in a later design if needed.

## Updates

Monitor OpenWrt release and security announcements. Update `versions.env`, verify the new bcm2711 profile and archive checksum from official metadata, resolve packages, review the lock diff, rebuild, repeat hardware smoke/stability testing, and only then deploy. Unattended upgrades are intentionally not implemented.
