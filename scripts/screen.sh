#!/bin/bash
# Optional: mirror (and control) the phone on the PC with scrcpy. The phone's own touchscreen works too.
# Re-opens automatically after the phone reboots. Ctrl+C to stop.
source "$(dirname "$0")/env.sh"
set +e
export ANDROID_SERIAL=172.16.42.1:5555
SC=$(ls -d "$SE1_WORK"/tools/scrcpy-linux-x86_64-*/ 2>/dev/null | tail -1)
[ -n "$SC" ] || fail "scrcpy not found - run scripts/00-host-setup.sh"
while true; do
  until adb connect 172.16.42.1:5555 2>/dev/null | grep -q 'connected to'; do sleep 5; done
  until [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do sleep 5; done
  echo "$(date +%T) phone ready - starting scrcpy"
  ADB="$(command -v adb)" "$SC/scrcpy" --max-size 568 --video-bit-rate 2M --max-fps 15 --stay-awake --no-audio --window-title "iPhone SE"
  echo "$(date +%T) scrcpy closed - waiting for phone"
  sleep 5
done
