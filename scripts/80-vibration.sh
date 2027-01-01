#!/bin/bash
# Optional: vibration. Run it while Android is ON (Terminal C said BOOTED), then restart the phone.
# Two parts, both in /data and started at every boot: a driver for the motor, and a helper inside the
# vibrator service of Google's emulator image, which otherwise only pretends to vibrate.
#   scripts/80-vibration.sh          build and install
#   scripts/80-vibration.sh --check  after the restart: one long buzz, and what the log says
#   scripts/80-vibration.sh --off    remove it, from the next restart
source "$(dirname "$0")/env.sh"; source "$(dirname "$0")/modules.sh"
T="$SE1_REPO/tools/vibration"; W="$ML/vibration"; S=/data/se1/vib
build() {
  need MODULES INPUT_EVDEV PINCTRL_APPLE_GPIO PM_GENERIC_DOMAINS_OF APPLE_PMGR_PWRSTATE
  prepare; rm -rf "$W"; mkdir -p "$W/stub"; cd "$W"
  cp "$T"/{se1_vib.c,Kbuild} "$SE1_KSRC/drivers/input/ff-memless.c" .; build_module "$W" se1-vib
  # the helper uses a few functions of Android's own libraries: empty stand-ins are enough to link it
  for l in c dl binder_ndk; do tiny -shared -Wl,-soname,lib$l.so -o stub/lib$l.so -x c /dev/null; done
  tiny -fPIC -shared -Wl,-soname,libse1haptics.so -Wl,-z,max-page-size=16384 -Wl,--hash-style=both -o libse1haptics.so \
    "$T/se1_haptics.c" -Wl,--no-as-needed -Lstub -lc -ldl -lbinder_ndk -Wl,--unresolved-symbols=ignore-all
  ok "libse1haptics.so"
}
case "${1:-}" in
  --build-only) REL="$2"; build; exit 0 ;;
  --check) connect
    a 'cmd vibrator_manager synced -f -d se1 oneshot 800; dmesg | grep "se1: vib" | tail; P=$(pidof android.hardware.vibrator-service.example); echo "helper inside the vibrator service: $(grep -c se1haptics /proc/${P%% *}/maps)"' || true
    exit 0 ;;
  --off) connect; a "find $PS -name se1-vib.rc -exec rm {} +; rm -rf $S"; ok "off from the next restart"; exit 0 ;;
  "") ;;
  *) stop "unknown option $1" ;;
esac

connect; phone_kernel
[ "$(a 'ls /vendor/bin/hw/android.hardware.vibrator-service.example' || true)" = /vendor/bin/hw/android.hardware.vibrator-service.example ] || stop "this Android has another vibrator service than the one this is made for"
say "Building the vibration driver for $REL"; build
say "Installing it"
a "mkdir -p $S; rm -f $S/trying"
timeout 60 adb push "$W/se1-vib.ko" "$W/libse1haptics.so" "$T/start.sh" "$T/hal.sh" $S/ | tail -1
a "chmod 755 $S $S/start.sh $S/hal.sh; chmod 644 $S/se1-vib.ko $S/libse1haptics.so; settings put system vibrate_on 1; settings put system haptic_feedback_enabled 1"
install_rc "$T/se1-vib.rc"
ok "ready: shut Android down, then boot it again"
