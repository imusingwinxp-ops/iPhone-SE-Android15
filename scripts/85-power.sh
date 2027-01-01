#!/bin/bash
# Optional: what makes it usable as an everyday phone. Run it while Android is ON (Terminal C said
# BOOTED), then shut Android down and boot it again. Three parts, all in /data:
#   - a battery percentage that doesn't jump around
#   - the backlight goes off together with the screen
#   - shutting down really switches the phone off
#   scripts/85-power.sh          build and install
#   scripts/85-power.sh --check  after the restart: is everything running?
#   scripts/85-power.sh --off    remove it, from the next restart
source "$(dirname "$0")/env.sh"; source "$(dirname "$0")/modules.sh"
T="$SE1_REPO/tools/power"; W="$ML/power"; S=/data/se1/power
build() {
  need MODULES REGMAP_I2C BACKLIGHT_CLASS_DEVICE CHARGER_APPLE_SN2400 BATTERY_BQ27XXX_HDQ
  prepare; rm -rf "$W"; mkdir -p "$W/off"; cp "$T/se1_off.c" "$T/Kbuild" "$W/off/"; build_module "$W/off" se1-off
  # nolibc: the kernel's own tiny C library, a few header files
  tiny -static -fno-asynchronous-unwind-tables -include "$SE1_KSRC/tools/include/nolibc/nolibc.h" \
    -Wl,-z,max-page-size=65536 -o "$W/se1-battery" "$T/se1_battery.c" -lgcc
  ok "se1-battery"
}
case "${1:-}" in
  --build-only) REL="$2"; build; exit 0 ;;
  --check) connect
    A=$(a 'dumpsys battery | grep level: | tr -dc 0-9' || true); B=$(a 'head -1 /dev/se1-battery/capacity' | grep -xE '[0-9]+' || true)
    if [ -n "$A" ] && [ -n "$B" ] && [ $((A-B)) -le 1 ] && [ $((B-A)) -le 1 ]; then ok "battery: Android shows $A%, the same as the steady level"
    else echo "    PROBLEM: battery: Android shows '$A', the steady level is '$B'. Keep the phone plugged in and restart it"; fi
    if [ "$(a 'ls -d /sys/module/se1_off' || true)" = /sys/module/se1_off ]; then ok "switching off: ready"
    else echo "    PROBLEM: switching off: not loaded"; fi
    a 'dmesg | grep "se1: off"; tail -5 /data/se1/power/log' || true
    exit 0 ;;
  --off) connect; a "find $PS -name se1-power.rc -exec rm {} +; rm -rf $S"; ok "off from the next restart"; exit 0 ;;
  "") ;;
  *) stop "unknown option $1" ;;
esac

connect; phone_kernel
BL=$(a 'ls -d /sys/class/backlight/* | head -1' || true)
case "$BL" in /sys/class/backlight/?*) ;; *) stop "no backlight found on the phone" ;; esac
say "Building for $REL"; build
say "Installing it"
# an older version of this kept the three parts in separate places
a "find $PS -name se1-battery.rc -exec rm {} +; find $PS -name se1-screen.rc -exec rm {} +; find $PS -name se1-off.rc -exec rm {} +; mkdir -p $S; rm -f $S/trying"
[ "$(a 'pidof se1-battery' || true)" = "" ] || a "stop se1battery; killall se1-battery; sleep 1; true"
timeout 60 adb push "$W/se1-battery" "$W/off/se1-off.ko" "$T/start.sh" $S/ | tail -1
a "chmod 755 $S $S/start.sh $S/se1-battery; chmod 644 $S/se1-off.ko; $S/se1-battery off"   # the chip's own percentage until the restart
sed "s#@BACKLIGHT@#$BL#" "$T/se1-power.rc" > "$W/se1-power.rc"
install_rc "$W/se1-power.rc"
ok "ready: shut Android down, then boot it again"
