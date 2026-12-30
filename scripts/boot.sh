#!/bin/bash
# Terminal 2: run AFTER turdusra1n has put the phone into PongoOS.
# Sends the boot file, sets up the USB network, waits for Android and connects adb.
source "$(dirname "$0")/env.sh"
set +e
IF=enx020000000002
BOOTFILE="$SE1_WORK/boot/m1n1-android.bin"
[ -f "$BOOTFILE" ] || fail "no boot file - run scripts/60-initramfs.sh"

adb kill-server >/dev/null 2>&1
sudo ss -ltnp | grep -q 10809 || sudo nbd-server -C /etc/nbd-server/config
sudo ss -ltnp | grep -q 10809 && ok "NBD server running" || fail "nbd-server did not start"

say "Sending boot file to PongoOS (a LIBUSB_ERROR_IO at the end is normal)"
printf '/send %s\nbootm\n' "$BOOTFILE" | sudo "$SE1_WORK/boot/pongoterm"

say "Waiting for the phone's USB network ($IF)"
until ip link show $IF >/dev/null 2>&1; do sleep 1; done
sleep 2
sudo nmcli device set $IF managed no 2>/dev/null
sudo ip addr flush dev $IF
sudo ip addr add 172.16.42.2/24 dev $IF
sudo ip link set $IF up
ping -c 3 172.16.42.1 || echo "no ping yet - see README troubleshooting"

say "Waiting for Android to boot (about 5 minutes; the phone shows the Google logo)"
export ANDROID_SERIAL=172.16.42.1:5555
until adb connect 172.16.42.1:5555 2>/dev/null | grep -q 'connected to'; do sleep 5; done
until [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do sleep 10; done
ok "BOOTED $(date +%T)"
adb shell 'settings put global stay_on_while_plugged_in 7; settings put system screen_off_timeout 2147483647; settings put global bluetooth_on 0' 2>/dev/null
timeout 10 adb shell 'echo "model=$(getprop ro.product.model)  memfd=$(getprop sys.use_memfd)"'
say "Done. Start scripts/screen.sh in another terminal to see and control the phone."
