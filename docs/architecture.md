# Architecture

The Pi routes a trusted `lan` zone to an untrusted `wan` zone. `lan` is `br-lan` at `192.168.10.1/24`; the private AP joins that bridge. Both `wwan` and `ethwan` are DHCP clients in the same firewall zone, but Ethernet is physically assigned to only one side at a time.

IPv4 uses firewall4 masquerading. IPv6 is intentionally retained: `wwan6` and `ethwan6` request DHCPv6 service and LAN advertises delegated prefixes. There is no NAT66. If an upstream does not delegate a prefix, clients retain local ULA connectivity but do not gain routed IPv6 through that uplink.

`usb_ap` and `usb_wwan` are logical role names, not enumeration names. They are disabled and unbound in the public image. The role utility validates two distinct present PHY MAC addresses and writes `wifi-device.macaddr`; OpenWrt uses this to identify the underlying radio. A fixed USB topology path is available when reliable unique MACs are not. Moving a path-bound adapter to another port changes its identity.

The built-in Broadcom radio receives no enabled interface. Before role assignment an unbound disabled template may be associated with it internally, but it cannot transmit; assigning a verified USB MAC rebinds the role.

Travelmate is installed and disabled. It is configured to use `wwan` only after the operator has created a station configuration.

## Connectivity measurement

A procd-supervised monitor combines netifd state for `wwan` and `ethwan` with active DNS and HTTP probes. Link transitions drive current/cumulative connection time and disconnect/reconnect counters; probe results drive internet-availability time and a reason-coded outage state. Overall link and internet state remain available while either upstream qualifies, so switching between working upstreams does not create a router-wide outage.

After each probe cycle, the monitor reads the kernel's preferred IPv4 default route and maps its device to the netifd layer-3 device for `wwan` or `ethwan`. It reports whether that active uplink passed verification and whether the other uplink also passed. The latter is described as a verified backup, not guaranteed failover: there is no multi-WAN policy manager in this image, and a probe failure that leaves a route administratively up may not move client traffic. Preferred-uplink changes after the initial boot baseline increment a lifetime counter and enter a newest-first log capped at 20 records. Route history uses its own persisted file so it remains distinct from outage records.

Overall availability uses router-on time as its denominator. Per-interface availability uses only that interface's link-up time and remains undefined until it has linked, preventing a deliberately unused uplink from being reported as unreliable. Completed outages record scope, client-impact classification, start/end time, duration, and initial cause in a newest-first list capped at 20 entries.

Recent health is accumulated into 96 wall-clock-aligned 15-minute buckets. Each bucket stores observed router time, overall verified-internet time and outage starts, plus link/verified time and outage starts for both uplinks. The dashboard sums and exposes the current and preceding 95 buckets, providing a bounded rolling view with at most 15 minutes of boundary approximation. It renders verified, router-wide outage, and unobserved seconds proportionally within each bucket and repeats the exact values in a semantic table. Unobserved time, including monitor downtime and powered-off periods, remains visible as missing coverage instead of inheriting the last state; the headline percentage requires at least one observed hour. Results older than `2 × interval + timeout` are treated as stale. Overlapping completed records are grouped into incidents in the browser while retaining their separate router-wide and uplink durations, then interleaved with route changes. Live counters stay in RAM; cumulative state, outage history, route history, and rolling buckets are atomically replaced in persistent storage hourly and at orderly shutdown.
