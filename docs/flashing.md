# Flashing

1. Run `make image` and verify `output/SHA256SUMS` with `sha256sum --check output/SHA256SUMS`.
2. Back up anything needed from the microSD card. Flashing destroys its contents.
3. Start Raspberry Pi Imager, choose the storage device carefully, select **Choose OS → Use custom**, and choose the generated `openwrt-*-rpi-4-squashfs-factory.img.gz`.
4. Do not apply Raspberry Pi OS customization settings to the OpenWrt image.
5. Eject the card cleanly, insert it into the powered-off Pi, connect direct Ethernet, and then power on.

The sysupgrade image is for upgrading an already-running matching OpenWrt installation. Do not use it for the first SD-card flash. This project never flashes media automatically.

When sysupgrade retains settings, the bootstrap treats Travelmate's restored `trm_enabled` value as authoritative. Enabled configurations regain service autostart without replacing their selected interface; disabled configurations remain disabled.
