# USB AP Recovery

The kernel may disconnect and re-enumerate an MT7612U adapter after a USB or
driver fault. Its stable USB topology path remains the same, but its transient
PHY name changes (for example, `phy1` becomes `phy4`). netifd can retain an
`up=true` status for the old PHY even though no AP interface exists.

`/etc/hotplug.d/ieee80211/90-travel-router-ap-recover` runs after a replacement
PHY is registered. It calls `travel-router-ap-recover`, which:

1. Finds enabled `mode ap` interfaces attached to `lan`.
2. Refuses to act on an intentionally disabled interface or radio.
3. Matches the new PHY to the AP's stable `wifi-device.path` using sysfs.
4. Checks `iw dev` for a real AP interface instead of trusting stale ubus state.
5. Locks and rate-limits recovery.
6. Cycles only the matching AP radio, refreshes netifd configuration, and
   verifies that the AP interface returns.

The hook does not restart wpad, alter credentials, enable a disabled AP, or
cycle the upstream station radio. An AP configured only by a transient PHY name
cannot be recovered safely; bind it to a verified physical path first. Moving a
path-bound adapter to another USB port intentionally changes its identity.

Inspect an active or newly re-enumerated AP PHY with:

```sh
travel-router-ap-recover status PHY
logread -e travel-router-ap-recover
iw dev
ubus call network.wireless status
```

For a controlled target test, keep Ethernet management connected, record the
AP's USB path and MAC, unplug/replug only that adapter, and verify that the SSID,
LAN bridge membership, and client connectivity return without cycling WWAN.
Repeat the test under traffic. A recovery event is not proof that the underlying
USB fault is harmless; continue checking `dmesg` for mt76, xHCI, undervoltage,
thermal, and power-supply errors.
