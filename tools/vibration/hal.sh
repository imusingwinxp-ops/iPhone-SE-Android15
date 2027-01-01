#!/system/bin/sh
# Runs Android's pretend vibrator service with our helper inside, which plays everything on the real
# motor. If the helper can't be loaded, the service runs as Google made it.
S=/data/se1/vib; L=/odm/lib64/libse1haptics.so; V=/vendor/bin/hw/android.hardware.vibrator-service.example
say() { echo "<4>se1: vibration: $*" > /dev/kmsg; }
i=0; while [ ! -d /sys/bus/platform/drivers/se1-vib ] && [ $i -lt 20 ]; do sleep 0.5; i=$((i+1)); done
cp $S/libse1haptics.so $L && chmod 644 $L || { say "no helper"; exec $V; }
t=$(date +%s); LD_PRELOAD=$L $V; r=$?
# ended by itself straight away: the helper doesn't fit this Android
[ $(($(date +%s) - t)) -lt 5 ] && { say "helper failed ($r), using the original service"; exec $V; }
exit $r
