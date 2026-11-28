#!/bin/sh
# Flash Omi DK1 firmware 1.0.4 (BasedHardware/omi, MIT) onto a Seeed XIAO nRF52840 Sense over USB serial DFU.
# No reset button needed: the 1200-baud touch drops the stock Arduino/Adafruit bootloader into DFU.
#   sh firmware/flash.sh [/dev/cu.usbmodemXXXX]
set -eu
URL=https://github.com/BasedHardware/omi/releases/download/Friend_v1.0.4/ota-update-friend-xiao_nrf52840_ble_sense-1.0.4.zip
SHA=6dd1968d7f7c7c9d5455000ae09a55168466a5613af26d6de439dcb11adb52c1
dir=$(dirname "$0")/cache
pkg="$dir/omi-dk1-1.0.4.zip"
mkdir -p "$dir"
[ -f "$pkg" ] || curl -sfL -o "$pkg" "$URL"
echo "$SHA  $pkg" | shasum -a 256 -c - >/dev/null || { echo "sha256 mismatch: $pkg"; exit 1; }
port=${1:-$(ls /dev/cu.usbmodem* 2>/dev/null | head -1)}
[ -n "$port" ] || { echo "no /dev/cu.usbmodem*: plug the XIAO in (once Omi runs it has no USB serial; double-tap reset for the bootloader)"; exit 1; }
echo "flashing $port"
uvx adafruit-nrfutil dfu serial --package "$pkg" -p "$port" -b 115200 --singlebank --touch 1200
echo "done: it advertises over BLE as 'Friend'"
