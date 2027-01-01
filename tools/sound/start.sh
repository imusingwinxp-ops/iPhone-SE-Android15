#!/system/bin/sh
# Started by Android's init at every boot (se1-sound.rc). Loads the speaker driver and lays our sound
# settings (48 kHz stereo) over Google's. If the phone restarts while the driver loads, "trying" is
# still there next time and sound is skipped.
S=/data/se1/sound; AP=/vendor/etc/primary_audio_policy_configuration.xml
say() { echo "<4>se1: sound: $*" > /dev/kmsg; }
grep -q '^se1_sound ' /proc/modules && exit 0
[ -f $S/trying ] && { say "skipped, the last start did not finish (delete $S/trying to retry)"; exit 0; }
touch $S/trying; sync
mount -o bind $S/policy.xml $AP; say "settings $?"
insmod $S/se1-sound.ko; say "driver $?"
sleep 10; rm -f $S/trying; sync
