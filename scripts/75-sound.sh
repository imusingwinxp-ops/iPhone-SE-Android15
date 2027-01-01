#!/bin/bash
# Optional: sound from the iPhone's own speaker. Run it while Android is ON (Terminal C said BOOTED).
# The kernel has no DMA engine, which the sound chip needs, so this builds everything that is missing
# into one module for the kernel that is running. It lives in /data and starts by itself at every boot.
#   scripts/75-sound.sh          build, install and start it (no restart needed)
#   scripts/75-sound.sh --check  is it working? Run it while something is playing
#   scripts/75-sound.sh --off    remove it
source "$(dirname "$0")/env.sh"
set -E
W="$SE1_WORK/sound"; K="$SE1_WORK/sound-build"; L="$W/build.log"; LV="${SE1_LLVM:-1}"
T="$SE1_REPO/tools/sound"
S=/data/se1/sound; PS=/data/se1/playstore; AP=/vendor/etc/primary_audio_policy_configuration.xml
export ANDROID_SERIAL=172.16.42.1:5555
trap 'echo "STOPPED at line $LINENO" >&2' ERR
stop() { trap - ERR; fail "$*"; }
a() { timeout 60 adb shell "$@" </dev/null 2>&1 | tr -d '\r'; }
connect() {
  timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
  [ "$(a 'getprop sys.boot_completed' || true)" = 1 ] || stop "Android must be on and connected"
  timeout 15 adb root >/dev/null 2>&1 || true; sleep 4; timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
}
build() {   # uses phone-config.gz (the running kernel's own settings) and $REL (its version)
  mkdir -p "$W" "$K"; : > "$L"
  zcat "$W/phone-config.gz" > "$K/.config.phone"
  if grep -q '^CONFIG_DMADEVICES=y' "$K/.config.phone"; then stop "this kernel has its own DMA engine, so this module is not for it"; fi
  for c in MODULES SND_SOC SND_SOC_APPLE_S8000_MCA SND_SOC_CS35L19 APPLE_SIO SND_PCM COMMON_CLK_APPLE_NCO I2C_APPLE; do
    grep -q "^CONFIG_$c=y" "$K/.config.phone" || stop "the kernel on the phone has no $c: re-run Step 3 and Step 8"; done
  cp "$K/.config.phone" "$K/.config"
  "$SE1_KSRC/scripts/config" --file "$K/.config" -d RUST      # not needed here, and slow to prepare
  make -C "$SE1_KSRC" O="$K" ARCH=arm64 LLVM="$LV" olddefconfig >> "$L" 2>&1 || stop "see $L"
  make -C "$SE1_KSRC" O="$K" ARCH=arm64 LLVM="$LV" KERNELRELEASE="$REL" -j"$(nproc)" modules_prepare >> "$L" 2>&1 || { tail -8 "$L"; stop "could not prepare the kernel source, see $L"; }
  rm -rf "$W/mod"; mkdir "$W/mod"; cd "$W/mod"
  cp "$T"/{se1_main.c,se1_pcm.c,se1_shim.h,Kbuild} .
  cp "$SE1_KSRC"/drivers/dma/{dmaengine.c,dmaengine.h,virt-dma.c,virt-dma.h,of-dma.c,apple-sio-dma.c} \
     "$SE1_KSRC"/sound/core/pcm_dmaengine.c "$SE1_KSRC"/sound/soc/soc-generic-dmaengine-pcm.c \
     "$SE1_KSRC"/sound/soc/apple/s8000-mca.c "$SE1_KSRC"/sound/soc/generic/{simple-card-utils.c,simple-card.c} .
  python3 "$T/stereo.py"
  make -C "$SE1_KSRC" O="$K" M="$PWD" ARCH=arm64 LLVM="$LV" KERNELRELEASE="$REL" KBUILD_MODPOST_WARN=1 modules >> "$L" 2>&1 || { grep error "$L" | head; stop "the module did not build, see $L"; }
  grep -aq "vermagic=$REL " se1-sound.ko || stop "the module is not for the kernel on the phone ($REL)"
  STRIP=$(command -v llvm-strip || ls /usr/bin/llvm-strip-* 2>/dev/null | head -1) || true; [ -z "$STRIP" ] || "$STRIP" -g se1-sound.ko
  cp se1-sound.ko ../se1-sound.ko; cd ..; ok "se1-sound.ko ($(du -h se1-sound.ko | cut -f1))"
}
case "${1:-}" in
  --build-only) REL="$2"; build; exit 0 ;;
  --check) connect
    a "cat /proc/asound/cards; dmesg | grep 'se1: sound' | tail -4; head -5 /proc/asound/card0/pcm0p/sub0/status; grep -E 'channels|rate|size' /proc/asound/card0/pcm0p/sub0/hw_params" || true
    exit 0 ;;
  --off) connect; a "find $PS -name se1-sound.rc -exec rm {} +; rm -rf $S"; ok "off from the next boot"; exit 0 ;;
  "") ;;
  *) stop "unknown option $1" ;;
esac

connect; mkdir -p "$W"
REL=$(a 'uname -r'); say "Building the sound module for $REL"
[ "$(a 'grep -c ^se1_sound /proc/modules' || true)" != 1 ] || stop "sound is already running. To install a new version: --off, restart the phone, then run this again"
timeout 60 adb exec-out cat /proc/config.gz > "$W/phone-config.gz" || true; gzip -t "$W/phone-config.gz" || stop "could not read the kernel settings from the phone"
build

say "Installing it"
a "umount $AP 2>/dev/null; true"; timeout 30 adb pull $AP "$W/policy-google.xml" | tail -1
# the speaker runs at 48 kHz: a changed copy of Google's settings is laid over the original
sed -e '/"primary output"/,/<\/mixPort>/s/samplingRates="[^"]*"/samplingRates="48000"/' \
    -e '/"primary output"/,/<\/mixPort>/s/channelMasks="[^"]*"/channelMasks="AUDIO_CHANNEL_OUT_STEREO"/' "$W/policy-google.xml" > "$W/policy.xml"
grep -q 'samplingRates="48000"' "$W/policy.xml" || stop "sound settings file not recognised"
D=$(a 'for d in product/etc/init system_ext/etc/init vendor/etc/init; do [ -d /$d ] && { echo $d; break; }; done' | head -1) || true
[ -n "$D" ] || stop "no start-up folder found on the phone"
a "mkdir -p $S $PS/$D; rm -f $S/trying"
timeout 60 adb push "$W/se1-sound.ko" "$W/policy.xml" "$T/start.sh" $S/ | tail -1
timeout 30 adb push "$T/se1-sound.rc" $PS/$D/se1-sound.rc | tail -1
# android.sh adds the folders listed in "dirs" to Google's read-only ones at every boot
a "chmod 755 $PS $PS/* $S $S/start.sh; d=$D; while :; do chmod 755 $PS/\$d; case \$d in */*) d=\${d%/*} ;; *) break ;; esac; done; chmod 644 $S/policy.xml $S/se1-sound.ko $PS/$D/se1-sound.rc
grep -qw $D $PS/dirs 2>/dev/null || echo \"\$(cat $PS/dirs 2>/dev/null) $D\" > $PS/dirs; sync"

say "Starting it"
a "sh $S/start.sh; dmesg | grep -E 'se1: sound|se1-sound' | tail -4; cat /proc/asound/cards"
[ "$(a 'ls /dev/snd/pcmC0D0p' || true)" = /dev/snd/pcmC0D0p ] || stop "the speaker did not appear"
a "for p in \$(ps -A -o PID,NAME | grep -E 'android.hardware.audio|audioserver' | awk '{print \$1}'); do kill \$p; done; sleep 10" || true
ok "ready: close any open video app, open it again and play something"
