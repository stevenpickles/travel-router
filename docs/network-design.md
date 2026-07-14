# Network Design

| Logical network | Device/source | IPv4 | Firewall zone |
|---|---|---|---|
| `lan` | `br-lan`, private AP, and optionally `eth0` | `192.168.10.1/24` static | `lan` |
| `wwan` | assigned USB station | DHCP client | `wan` |
| `ethwan` | `eth0` only in WAN mode | DHCP client | `wan` |

LAN DHCP leases cover `.100` through `.249`. dnsmasq provides DNS caching and rejects private-address rebinding. LAN input/output are accepted; forwarding is allowed only by the explicit LAN-to-WAN forwarding. WAN input and forwarding are rejected except DHCPv6 and required ICMPv6 control traffic. IPv4 masquerading is enabled on WAN.

`wwan6` and `ethwan6` are DHCPv6 aliases. Firewall policy applies equally to IPv4 and IPv6. There are no rules exposing ports 22, 80, or 443 from WAN.

Ethernet mode changes alter bridge membership and the `ethwan` protocol/device together, then validate that exactly one side owns `eth0`. Firewall zone membership remains attached to logical interfaces and therefore does not need rewriting.
