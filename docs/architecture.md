# Architecture

The Pi routes a trusted `lan` zone to an untrusted `wan` zone. `lan` is `br-lan` at `192.168.10.1/24`; the private AP joins that bridge. Both `wwan` and `ethwan` are DHCP clients in the same firewall zone, but Ethernet is physically assigned to only one side at a time.

IPv4 uses firewall4 masquerading. IPv6 is intentionally retained: `wwan6` and `ethwan6` request DHCPv6 service and LAN advertises delegated prefixes. There is no NAT66. If an upstream does not delegate a prefix, clients retain local ULA connectivity but do not gain routed IPv6 through that uplink.

`usb_ap` and `usb_wwan` are logical role names, not enumeration names. They are disabled and unbound in the public image. The role utility validates two distinct present PHY MAC addresses and writes `wifi-device.macaddr`; OpenWrt uses this to identify the underlying radio. A fixed USB topology path is available when reliable unique MACs are not. Moving a path-bound adapter to another port changes its identity.

The built-in Broadcom radio receives no enabled interface. Before role assignment an unbound disabled template may be associated with it internally, but it cannot transmit; assigning a verified USB MAC rebinds the role.

Travelmate is installed and disabled. It is configured to use `wwan` only after the operator has created a station configuration.

## Connectivity measurement

A procd-supervised monitor combines netifd state for `wwan` and `ethwan` with active DNS and HTTP probes. Link transitions drive current/cumulative connection time and disconnect/reconnect counters; probe results drive internet-availability time and a reason-coded outage state. Overall link and internet state remain available while either upstream qualifies, so switching between working upstreams does not create a router-wide outage.

Overall availability uses router-on time as its denominator. Per-interface availability uses only that interface's link-up time and remains undefined until it has linked, preventing a deliberately unused uplink from being reported as unreliable. Completed outages record scope, start/end time, duration, and initial cause in a newest-first list capped at 20 entries. Live counters stay in RAM; cumulative state and outage history are atomically checkpointed to persistent storage hourly and at orderly shutdown.
