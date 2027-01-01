#!/bin/bash
# Terminal C: run AFTER turdusra1n has put the phone into PongoOS.
# Sends the boot file, keeps the USB network up, waits for Android and shows its status.
source "$(dirname "$0")/env.sh"
set +e +o pipefail
IF=enx020000000002
LOG="$SE1_WORK/boot-kmsg.log"
BOOTFILE="$SE1_WORK/boot/m1n1-android.bin"
export ANDROID_SERIAL=172.16.42.1:5555
[ -f "$BOOTFILE" ] || fail "no boot file - run scripts/60-initramfs.sh"
sudo -v || exit 1
timeout 5 adb kill-server >/dev/null 2>&1; pkill -x adb 2>/dev/null

# a fresh server drops dead connections from earlier boots. One phone at a time: they share /data
sudo pkill nbd-server; sleep 1
sudo nbd-server -C /etc/nbd-server/config
sudo ss -ltnp | grep -q 10809 && ok "NBD server running" || fail "nbd-server did not start"

# keep the PC's address on the link: Android freezes if it disappears for long
sudo pkill -f 'se1-[g]uard' 2>/dev/null
sudo setsid timeout 14400 bash -c ': se1-guard
while true; do
  if [ -e /sys/class/net/'$IF' ] && ! ip -4 -br addr show '$IF' | grep -q 172.16.42.2; then
    nmcli device set '$IF' managed no >/dev/null 2>&1
    ip addr replace 172.16.42.2/24 dev '$IF' 2>/dev/null; ip link set '$IF' up 2>/dev/null
  fi
  sleep 1
done' </dev/null >/dev/null 2>&1 &

say "Sending boot file to PongoOS (a LIBUSB_ERROR_IO at the end is normal)"
(printf '/send %s\nbootm\n' "$BOOTFILE" | sudo timeout 180 "$SE1_WORK/boot/pongoterm") &
for _ in $(seq 180); do [ -e /sys/class/net/$IF ] && break; sleep 1; done
[ -e /sys/class/net/$IF ] || fail "the phone's USB network never appeared - watch the phone's screen, then try again from DFU mode"
sudo pkill pongoterm; sleep 3
ping -c 3 172.16.42.1 | tail -2

say "Waiting for Android, 1 to 5 minutes (. = link up, X = link down)"
up=; down=0; told=
for _ in $(seq 120); do
  sleep 5
  if ping -c1 -W1 172.16.42.1 >/dev/null 2>&1; then printf .; down=0; else printf X; down=$((down+1)); fi
  [ -z "$told" ] && grep -aq 'se1: network keeper running' "$LOG" 2>/dev/null && { printf ' [Android starting] '; told=1; }
  [ $down -ge 8 ] && break
  [ $down -gt 0 ] && continue
  timeout 8 adb connect $ANDROID_SERIAL >/dev/null 2>&1
  [ "$(timeout 8 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && { up=1; break; }
done
echo
if [ -z "$up" ]; then
  echo "Last kernel messages:"; grep -avE 'ontrol message|avc' "$LOG" 2>/dev/null | cut -c1-180 | tail -25
  echo "USB events:"; sudo dmesg -T | grep -iE 'usb .*(disconnect|new|reset)|cdc_ncm|enx02' | tail -10
  fail "Android did not finish booting"
fi
ok "BOOTED $(date +%T)"
# Google's emulator image never turns the screen off: make that one minute, and keep your own choice after that
adb shell '[ "$(settings get system screen_off_timeout)" != 2147483647 ] || { settings put global stay_on_while_plugged_in 0; settings put system screen_off_timeout 60000; }; settings put global bluetooth_on 0' 2>/dev/null
sleep 10
timeout 15 adb root >/dev/null 2>&1; sleep 4; timeout 10 adb connect $ANDROID_SERIAL >/dev/null 2>&1
timeout 20 adb shell 'dumpsys SurfaceFlinger' | grep -m1 'GLES:' | cut -c1-140
timeout 20 adb shell 'grep -E "MemAvail|SwapTotal" /proc/meminfo; echo "Temperature: $(($(cat /sys/class/thermal/thermal_zone0/temp)/1000)) C"'
say "Done. Give it 2-3 minutes to settle; the first minutes are the busiest."
