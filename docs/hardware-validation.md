# Hardware Validation

Run this before enabling either radio and save the complete output:

```sh
travel-router-wireless-diagnostics | tee /tmp/travel-router-wireless-diagnostics.txt
```

The collector allowlists UCI and runtime fields, redacts SSIDs and credential values, and includes the required commands below. `travel-router-radio-discovery` is retained as a compatibility alias. Review the collected log excerpts before sharing them.\n\nThe required commands may also be run individually:

```sh
lsusb
lsusb -nn
lsusb -t
dmesg | grep -Ei 'usb|mt76|mt7612|wlan|ieee80211|firmware'
iw phy
iw dev
ubus call system board
ubus call network.wireless status
```\n\nDo not share raw `uci show wireless` or raw `ubus call network.wireless status` output after credentials are configured: both can include Wi-Fi keys. Use the collector for shareable diagnostics.

Also inspect stable identities and drivers:

```sh
for phy in /sys/class/ieee80211/phy*; do
  printf '%s mac=%s path=%s driver=%s\n' \
    "$(basename "$phy")" \
    "$(cat "$phy/macaddress")" \
    "$(readlink -f "$phy/device")" \
    "$(basename "$(readlink -f "$phy/device/driver")")"
done
```

Expected—but not yet hardware-verified—for a genuine AWUS036ACM is USB `0e8d:7612`, driver `mt76x2u`, and one PHY per adapter. Product text alone is not proof. Confirm two distinct permanent MAC addresses, unplug one adapter at a time to associate each physical unit, label them, and then assign roles:

```sh
travel-router-wireless-roles assign AP_MAC WWAN_MAC CC
travel-router-wireless-roles status
```

Use `assign-path` only if MAC identity is unusable and the adapters will remain in fixed Pi USB ports. Re-run discovery after cold boots and unplug/replug cycles. If MAC binding does not restore roles consistently, capture logs before considering a hotplug mechanism.

Check Pi power and thermal state during load:

```sh
cat /sys/class/thermal/thermal_zone0/temp
dmesg | grep -Ei 'under.?voltage|voltage|throttl|usb|mt76'
logread | grep -Ei 'usb|mt76|wlan|hostapd|wpa_supplicant'
```
