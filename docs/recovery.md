# Recovery

Collect `logread`, `dmesg`, `ubus call system board`, `ubus call network.interface dump`, and the radio discovery report before resetting when access is still possible.

## Ethernet-mode rollback

Mode changes automatically revert after 120 seconds unless confirmed. From AP or serial management:

```sh
travel-router-ethernet-mode rollback
travel-router-ethernet-mode lan
travel-router-ethernet-mode confirm
```

After LAN is restored, connect a laptop directly and renew its DHCP lease. The router is `192.168.50.1`.

## Serial console

Use only a **3.3 V TTL** USB serial adapter. RS-232 voltage levels or 5 V logic can destroy the Pi. Connect ground, adapter RX to Pi TX, and adapter TX to Pi RX; do not connect the adapter's VCC pin. Confirm Raspberry Pi GPIO pin numbering from official Pi documentation before wiring. Start at 115200 baud, 8 data bits, no parity, 1 stop bit.

Serial console availability and the exact Pi 4 failsafe prompt remain hardware-validation items. If the OpenWrt prompt appears, press `f` followed by Enter during the four-second failsafe window. A standard Pi 4B has no router reset button, so no GPIO/button trigger is assumed.

In confirmed SquashFS failsafe:

```sh
mount_root
uci set travel_router.ethernet.mode='lan'
# Repair /etc/config/network with UCI, or reset all overlay configuration:
firstboot -y
reboot -f
```

Failsafe normally uses `192.168.1.1` without DHCP, not the project's normal address. Configure the laptop statically, for example `192.168.1.10/24`, only after the target console confirms failsafe mode.

## microSD recovery

Power off before removing the card. Mount writable partitions on a Linux system to copy logs/configuration where possible. The deterministic recovery is to verify and reflash the factory image with Raspberry Pi Imager. Reflashing destroys configuration and secrets stored on the card.

If a normal shell is available and only configuration should be reset, use `firstboot -y && reboot`. This restores the public image defaults: direct Ethernet LAN and disabled radios.
