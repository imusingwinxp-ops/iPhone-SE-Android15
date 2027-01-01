#!/system/bin/sh
# Started by Android's init at every boot (se1-sound.rc). Loads the sound driver, lays our sound
# settings (48 kHz stereo) over Google's, then moves the sound between the speaker and the headphone
# jack when something is plugged in or out.
# If the phone restarts while a driver loads, its "trying" file is still there next time and that
# way of loading it is skipped: first with headphones, then the speaker alone.
S=${SE1_S:-/data/se1/sound}; AP=/vendor/etc/primary_audio_policy_configuration.xml
say() { echo "<4>se1: sound: $*" > /dev/kmsg; }
load() {   # $1 its "trying" file, then options for the driver
  T=$1; shift
  [ -f $S/$T ] && { say "skipped ($T), the last start did not finish (delete $S/$T to retry)"; return 1; }
  touch $S/$T; sync; insmod $S/se1-sound.ko "$@"; r=$?; say "driver $r $*"
  (sleep 10; rm -f $S/$T; sync) &
  return $r
}
node() {   # make Android's speaker device lead to sound card $1
  n=$(cat /sys/class/sound/pcmC$1D0p/dev) || return 1
  rm -f /dev/snd/se1new; mknod /dev/snd/se1new c ${n%:*} ${n#*:} || return 1
  chown 1000:1005 /dev/snd/se1new; chmod 660 /dev/snd/se1new; mv -f /dev/snd/se1new /dev/snd/pcmC0D0p
}
reopen() { # Android's sound service only opens the device when it starts
  for p in $(ps -A -o PID,NAME 2>/dev/null | grep -E 'android.hardware.audio|audioserver' | awk '{print $1}'); do kill $p; done
}

if ! grep -q '^se1_sound ' /proc/modules 2>/dev/null; then
  [ -f $S/policy.xml ] && { mount -o bind $S/policy.xml $AP; say "settings $?"; }
  load trying-headphones || load trying headphones=0
  sleep 3
fi
[ -e /dev/snd/controlC1 ] || exit 0
# the amplifier can go 30 dB louder than this: "volume" in the sound folder holds how far below full it is
say "$($S/se1-jack volume $(cat $S/volume 2>/dev/null || echo 30))"
now=0
while true; do
  new=$($S/se1-jack wait $now)
  case $new in
    1) node 1 && { reopen; say "headphones in"; } ;;
    0) node 0 && { reopen; say "headphones out"; } ;;
    *) say "jack: $new"; sleep 30; continue ;;
  esac
  now=$new
done
