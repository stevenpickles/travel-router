# Test Plan

Record date, commit, image checksum, Pi revision, power supply, SD card, adapter labels/MACs/USB IDs, regulatory country, and every command result. Build-time or static success is not hardware evidence.

## Level 1 — repository and CI

```sh
make check
make image
sha256sum --check output/SHA256SUMS
```

Pass criteria: shell syntax and ShellCheck succeed; secret scan is clean; required files exist; Image Builder checksum and package lock match; generated command includes explicit profile/packages/files; both SquashFS images, checksum file, package manifest, and metadata exist.

## Level 2 — static OpenWrt configuration

Pass criteria: LAN is `192.168.10.1/24`; DHCP is `.100–.249`; `eth0` belongs to exactly one mode; firewall has only LAN→WAN forwarding and WAN masquerading; ports 22/80/443 are not admitted from WAN; both wireless roles and interfaces start disabled; no key/SSID other than the generic local SSID is embedded; DHCPv6 aliases and ICMPv6 control policy are intentional.

## Level 3 — target smoke tests

1. Boot and capture `ubus call system board`, `logread`, and `dmesg`.
2. Direct laptop Ethernet receives a `.100–.249` lease; ping and DNS to `192.168.10.1` work.
3. LuCI HTTPS and SSH work on LAN. From each active WAN, connection attempts to ports 22, 80, and 443 fail.
4. Run every command in `hardware-validation.md`; confirm two adapters, correct USB IDs, `mt76x2u`, distinct PHYs and permanent MACs.
5. Assign roles, set a unique AP credential, enable AP, and verify a client lease, DNS, and access to LuCI.
6. Add an upstream SSID in LuCI, verify `ifstatus wwan`, default route, DNS, and Internet access from the LAN client.
7. Verify IPv4 NAT using `tcpdump`; if delegated IPv6 is available, verify global addressing and unsolicited inbound rejection.
8. Switch Ethernet LAN→WAN with rollback, then confirm from AP/serial; verify DHCP and Internet. Switch back, confirm, reboot, and verify persistence.
9. Reboot repeatedly and unplug/replug each adapter individually; verify AP/station roles stay with the labeled MACs.
10. Enable Travelmate, discover/save a test network, force loss/recovery, and verify reconnection. Test a consenting captive portal and confirm manual login works.
11. On Status → Overview, compare the active-path card with `ip -4 route show default`, then bring both uplinks online and confirm the non-default path is described as a verified backup. Do not treat that label alone as proof of automatic failover. Verify the responsive uplink cards and current/cumulative values through Wi-Fi loss/recovery, Ethernet loss/recovery, and route changes. Confirm individual-upstream availability is **N/A** before its first link and thereafter uses link-up time, while overall availability uses observed router-on time. Before one observed hour, confirm the headline says **Collecting data** and the timeline/coverage show unobserved time. Block DNS and the configured web canary independently, then exercise a captive-portal response; confirm matching failure reasons and red timeline segments. Confirm an uplink disruption with preserved internet is amber and labeled **Uplink only**, while loss of every working uplink increments the router-wide card and is labeled **Router-wide**. Verify overlapping overall/uplink records appear as one incident with separate client-impact and incident-span durations. Prevent probes for longer than `2 × interval + timeout` and confirm online badges become stale. Reboot to confirm persistence, create more than 20 completed outages to confirm the underlying history is bounded, and reset from LuCI to confirm lifetime totals, rolling values, and incidents are cleared.

Useful runtime commands:

```sh
ifstatus lan
ifstatus wwan
ifstatus ethwan
ubus call network.interface dump
nft list ruleset
travel-router-connectivity status
logread -e firewall -e hostapd -e wpa_supplicant -e travelmate
tcpdump -ni any 'port 53 or port 67 or port 68'
```

## Level 4 — stability

- 25 cold power cycles and 25 warm reboots with role/status capture after each.
- 25 resets/unplug-replug cycles per USB adapter.
- Repeated upstream AP loss/recovery and Ethernet insertion/removal in each mode.
- Concurrent downstream and upstream load using `iperf3`, while running long-duration ping and DNS queries.
- At least 24 hours under representative traffic, recording thermal readings and DNS continuity.
- Review `dmesg`/`logread` for mt76 firmware, USB reset/disconnect, hostapd, supplicant, OOM, undervoltage, and throttling errors.

Any role swap, management exposure from WAN, crash, persistent USB error, silent DNS failure, or mode inconsistency is a release blocker.
