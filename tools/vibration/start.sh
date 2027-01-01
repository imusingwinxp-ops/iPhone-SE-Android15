#!/system/bin/sh
# Started by Android's init at every boot (se1-vib.rc). Loads the motor driver. If the phone restarts
# while it loads, "trying" is still there next time and it is skipped.
S=/data/se1/vib; V=android.hardware.vibrator-service.example
say() { echo "<4>se1: vibration: $*" > /dev/kmsg; }
if [ ! -d /sys/bus/platform/drivers/se1-vib ]; then
  [ -f $S/trying ] && { say "skipped, the last start did not finish (delete $S/trying to retry)"; exit 0; }
  touch $S/trying; sync; insmod $S/se1-vib.ko; say "driver $?"
  sleep 10; rm -f $S/trying; sync
fi
# init should have started the service through hal.sh. If it started Google's own, swap it here.
sleep 10; p=$(pidof $V)
if [ -z "$p" ] || ! grep -q se1haptics /proc/${p%% *}/maps; then
  say "swapping the vibrator service"; setprop ctl.stop vendor.vibrator-default; sleep 1; sh $S/hal.sh
fi
