# OpenWrt Raspberry Pi Travel Router

A reproducible, security-conscious OpenWrt Image Builder project for a Raspberry Pi 4B with two operator-verified USB Wi-Fi adapters. One adapter is assigned to a private AP and the other to an upstream station. Ethernet can be switched safely between LAN and WAN.

> **Maturity: pre-hardware-validation.** The build and configuration can be validated on Linux, but no claim is made that a particular Pi or adapter has passed the target test plan.

## Status

| Capability | Implemented | Statically validated | Hardware tested | Status |
|---|---:|---:|---:|---|
| Pinned OpenWrt Image Builder | Yes | Yes | N/A | Ready |
| LAN, DHCP, DNS, firewall4, NAT | Yes | Yes | No | Target test required |
| LuCI HTTPS and LAN-only SSH policy | Yes | Yes | No | Target test required |
| USB AP/station role assignment | Yes | Yes | No | MAC/path verification required |
| Ethernet LAN/WAN selector and rollback | Yes | Partial | No | Target test required |
| Travelmate packages and base integration | Yes | Yes | No | Disabled until configured |
| Upstream uptime and internet availability dashboard | Yes | Yes | No | Target test required |
| Automatic multi-WAN/failover | No | No | No | Roadmap |
| VPN, AdGuard Home, SQM, PBR | No | No | No | Out of milestone 1 |

## Supported hardware

- Raspberry Pi 4B, OpenWrt target `bcm27xx/bcm2711`, 64-bit profile `rpi-4`.
- Two adapters that the operator verifies as MediaTek MT7612U and confirms are supported by `kmod-mt76x2u`.
- The likely intended product is **AWUS036ACM**, not “AWUS036CM.” ALFA lists AWUS036ACM as MT7612U and normally `0e8d:7612`; verify the devices you actually own.

This project does not claim support for arbitrary USB Wi-Fi adapters or clones with different chipsets.

## Architecture

```mermaid
flowchart LR
  Hotel[Hotel Wi-Fi] -->|USB station / wwan| WAN[firewall4 wan zone]
  Ethernet[Pi eth0] -->|selectable ethwan| WAN
  WAN -->|NAT for IPv4| Router[Pi 4B]
  Router --> LAN[br-lan / 192.168.10.1]
  LAN -->|USB AP| Clients[Private clients]
  Ethernet -->|default LAN mode| LAN
```

Radio and interface enumeration names are not identities. Role configuration binds to an adapter's verified permanent MAC address, with a fixed USB PHY path as fallback.

## Build

On a Linux x86-64 host:

```sh
make check
make image
```

The first run downloads the official OpenWrt 25.12.5 Image Builder and verifies its pinned SHA-256. Artifacts are placed in `output/`. The normal build does not need root. See [docs/build.md](docs/build.md).

An ignored private overlay is opt-in:

```sh
mkdir -p private/files
PRIVATE_OVERLAY=1 make image
```

Never upload private build artifacts.

## Flash and first boot

Use Raspberry Pi Imager, choose **Use custom**, and select the generated `*-rpi-4-squashfs-factory.img.gz`. Do not write media while it is mounted. See [docs/flashing.md](docs/flashing.md).

1. Leave both USB Wi-Fi adapters disconnected for the first management login.
2. Connect a laptop directly to Pi Ethernet and boot. The laptop should receive `192.168.10.100–249`.
3. Open `https://192.168.10.1/`; accept the one-time self-signed-certificate warning.
4. Log in as `root` with an empty password and immediately set a unique root password. Until this is done, treat the Ethernet cable as a trusted local console.
5. Attach the adapters and collect discovery output:

   ```sh
   travel-router-wireless-diagnostics | tee /tmp/travel-router-wireless-diagnostics.txt
   ```

6. Physically identify the two permanent MAC addresses and assign roles with your real regulatory country code:

   ```sh
   travel-router-wireless-roles assign AP_MAC WWAN_MAC CC
   ```

7. In LuCI, set a unique AP passphrase of at least 16 characters, confirm WPA2/WPA3 mixed mode, and enable `local_ap`/`usb_ap`. Add upstream networks under Wireless or Travelmate; no upstream SSID is shipped.

Travelmate is disabled on a fresh installation. After it is explicitly enabled, sysupgrade with retained settings preserves both `trm_enabled` and the selected Travelmate interface and restores service autostart. An explicitly disabled configuration remains disabled.

## Ethernet mode

```sh
travel-router-ethernet-mode status
travel-router-ethernet-mode wan
travel-router-ethernet-mode confirm
travel-router-ethernet-mode lan
travel-router-ethernet-mode rollback
```

Changes default to a 120-second rollback window. Moving the active management port to WAN can disconnect the session; use AP or serial access to confirm, or let it roll back.

## Connectivity statistics

LuCI's **Status → Overview** page leads with an actionable banner for an ongoing outage or active-route mismatch, followed by cards for current internet state, the active default-route uplink, rolling 24-hour availability, router-wide outages, and uninterrupted verified-internet time. Responsive Wi-Fi and Ethernet cards make the current connection session, total connected time, 24-hour availability, and disconnect/reconnect totals explicit. Overlapping records from the 20 most recent completed outages are grouped into incidents that separate router-wide impact from the wider uplink disruption.

The monitor probes each linked uplink once per minute. Verified internet requires two of three hostname-based HTTP checks: Google's `connectivitycheck.gstatic.com` must return 204, Microsoft's `www.msftconnecttest.com` must return 200 with `Microsoft Connect Test`, and Mozilla's `detectportal.firefox.com` must return 200 with `success`. Redirects, replacement content, and unexpected responses do not satisfy the quorum. In parallel, interface-bound ICMP probes test `1.1.1.1`, `1.0.0.1`, `8.8.8.8`, and `8.8.4.4`; two replies establish DNS-independent IP reachability. IP-only reachability is displayed as **Degraded** and does not count as verified-internet uptime.

Overall availability is verified-internet time divided by observed router-on time. Each individual upstream's availability is divided by the time that upstream had a link, so a deliberately unused interface does not lower its percentage; an interface that has never linked displays **N/A**. The 24-hour timeline uses bounded 15-minute buckets: green is verified online, amber is an uplink disruption while internet remained available, red is router-wide outage time, and gray is unobserved time. Colors occupy only the proportion of each bucket they represent, and a collapsed table exposes exact durations without relying on hover or color. The headline percentage remains **Collecting data** until one hour has been observed and always displays its coverage. Failure labels distinguish a disconnected link, missing interface/device/DNS configuration, DNS failure, web timeout/failure, captive portal, and unexpected HTTP response. A result older than twice the configured interval plus one probe timeout is shown as stale instead of online.

The active-path card maps the kernel's preferred IPv4 default route to `wwan` or `ethwan`. **Verified backup** means both uplinks independently passed the probes; it does not assert that policy-managed failover is configured. A warning is shown when the preferred route fails while another uplink passes, because client traffic may remain on the failing path. The newest 20 preferred-route changes appear chronologically with connectivity incidents. Automatic multi-WAN remains outside this milestone.

```sh
travel-router-connectivity status
travel-router-connectivity reset
```

Web probe records, fixed IPs, quorum thresholds, interval, timeout, checkpoint interval, and monitored interfaces are configurable in `/etc/config/travel_router`. A web record is `status|marker|URL`; `-` disables body matching and `~` represents a space in a marker. Lists are bounded to five web probes and eight IPv4 probes. Statistics, outage history, route-change history, and the rolling window are checkpointed hourly and on an orderly shutdown, and all survive sysupgrade. An abrupt power loss can discard up to one hour of recent measurements. Resetting statistics also clears completed outages, route changes, and the rolling window.

## Security and recovery

WAN input and WAN-to-LAN forwarding are rejected. LuCI has no WAN allow rule, Dropbear binds to LAN, the AP starts disabled, and no credential or private key is included. NAT is a routing boundary, not a substitute for patched endpoints, local firewalls, or end-to-end encryption. Read [SECURITY.md](SECURITY.md) and [docs/security.md](docs/security.md).

Recovery options are direct Ethernet after rollback, 3.3 V TTL serial console, mounting/reflashing the microSD card, or a SquashFS configuration reset. A Pi 4B has no router reset button; no button procedure is assumed. See [docs/recovery.md](docs/recovery.md).

## Untested assumptions and roadmap

- The actual adapters, USB IDs, permanent MAC behavior, driver binding, AP/station concurrency, power budget, thermal behavior, and cold-boot ordering require hardware evidence.
- Serial failsafe entry must be confirmed on the target before it is relied upon.
- Later milestones may evaluate WireGuard, Tailscale, AdGuard Home, SQM, policy routing, automatic failover, captive-portal helpers, and a custom LuCI page. None are present now.

See [docs/test-plan.md](docs/test-plan.md) for acceptance tests and [docs/architecture.md](docs/architecture.md) for design details.
