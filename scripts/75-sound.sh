#!/bin/bash
# Optional: sound from the iPhone's own speaker and headphone jack. Run it while Android is ON
# (Terminal C said BOOTED). The kernel has no DMA engine, which the sound chips need, so this builds
# everything that is missing into one module. It lives in /data and starts by itself at every boot.
#   scripts/75-sound.sh             build, install and start it
#   scripts/75-sound.sh --check     is it working? Run it while something is playing
#   scripts/75-sound.sh --volume N  headphone loudness: dB below full, from 50 (silent) to 0 (loudest). Starts at 30
#   scripts/75-sound.sh --off       remove it, from the next restart
source "$(dirname "$0")/env.sh"; source "$(dirname "$0")/modules.sh"
T="$SE1_REPO/tools/sound"; W="$ML/sound"; S=/data/se1/sound
AP=/vendor/etc/primary_audio_policy_configuration.xml
build() {
  if has DMADEVICES; then stop "this kernel has its own DMA engine, so this module is not for it"; fi
  need MODULES SND_SOC SND_SOC_APPLE_S8000_MCA SND_SOC_CS35L19 SND_SOC_CS42L71 APPLE_SIO SND_PCM SND_JACK COMMON_CLK_APPLE_NCO I2C_APPLE SPI_APPLE
  prepare; rm -rf "$W"; mkdir -p "$W"; cd "$W"
  cp "$T"/{se1_main.c,se1_pcm.c,se1_shim.h,Kbuild} .
  cp "$SE1_KSRC"/drivers/dma/{dmaengine.c,dmaengine.h,virt-dma.c,virt-dma.h,of-dma.c,apple-sio-dma.c} \
     "$SE1_KSRC"/sound/core/pcm_dmaengine.c "$SE1_KSRC"/sound/soc/soc-generic-dmaengine-pcm.c \
     "$SE1_KSRC"/sound/soc/apple/s8000-mca.c "$SE1_KSRC"/sound/soc/generic/{simple-card-utils.c,simple-card.c} .
  python3 "$T/stereo.py"; build_module "$W" se1-sound
  tiny -static -o se1-jack "$T/se1_jack.c"; ok "se1-jack"
}
case "${1:-}" in
  --build-only) REL="$2"; build; exit 0 ;;
  --check) connect
    a "cat /proc/asound/cards; dmesg | grep -E 'se1: sound|cs42l71.*(plug|head)' | tail -8; for c in 0 1; do echo \"card \$c: \$(head -1 /proc/asound/card\$c/pcm0p/sub0/status)\"; done" || true
    exit 0 ;;
  --volume) case "${2:-}" in [0-9]|[1-4][0-9]|50) ;; *) stop "give a number from 50 (silent) to 0 (loudest)" ;; esac
    connect; a "echo $2 > $S/volume; $S/se1-jack volume $2"; exit 0 ;;
  --off) connect; a "find $PS -name se1-sound.rc -exec rm {} +; rm -rf $S"; ok "off from the next restart"; exit 0 ;;
  "") ;;
  *) stop "unknown option $1" ;;
esac

connect; phone_kernel; say "Building the sound module for $REL"; build
RUNNING=$(a 'grep -c ^se1_sound /proc/modules' || true)

say "Installing it"
a "umount $AP 2>/dev/null; true"; timeout 30 adb pull $AP "$W/policy-google.xml" | tail -1
# the speaker runs at 48 kHz: a changed copy of Google's settings is laid over the original
sed -e '/"primary output"/,/<\/mixPort>/s/samplingRates="[^"]*"/samplingRates="48000"/' \
    -e '/"primary output"/,/<\/mixPort>/s/channelMasks="[^"]*"/channelMasks="AUDIO_CHANNEL_OUT_STEREO"/' "$W/policy-google.xml" > "$W/policy.xml"
grep -q 'samplingRates="48000"' "$W/policy.xml" || stop "sound settings file not recognised"
a "mkdir -p $S; rm -f $S/trying*"
timeout 60 adb push "$W/se1-sound.ko" "$W/se1-jack" "$W/policy.xml" "$T/start.sh" $S/ | tail -1
a "chmod 755 $S $S/start.sh $S/se1-jack; chmod 644 $S/policy.xml $S/se1-sound.ko"
install_rc "$T/se1-sound.rc"
if [ "$RUNNING" = 1 ]; then a "mount -o bind $S/policy.xml $AP"; ok "installed: the new version starts at the next restart"; exit 0; fi

say "Starting it"
a "setsid sh $S/start.sh > /dev/null 2>&1 < /dev/null & sleep 8; dmesg | grep -E 'se1: sound|se1-sound' | tail -6; cat /proc/asound/cards"
[ "$(a 'ls /dev/snd/pcmC0D0p' || true)" = /dev/snd/pcmC0D0p ] || stop "the speaker did not appear"
a "for p in \$(ps -A -o PID,NAME | grep -E 'android.hardware.audio|audioserver' | awk '{print \$1}'); do kill \$p; done; sleep 10" || true
ok "ready: close any open video app, open it again and play something"
