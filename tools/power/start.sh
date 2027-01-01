#!/system/bin/sh
# Started by Android's init at every boot (se1-power.rc): first argument "battery" or "off".
S=/data/se1/power
case "$1" in
  battery) exec $S/se1-battery ;;
  off)
    # If the phone restarts while the driver loads, "trying" is still there next time and it is skipped
    [ -d /sys/module/se1_off ] && exit 0
    [ -f $S/trying ] && { echo "<4>se1: off: skipped, the last start did not finish (delete $S/trying to retry)" > /dev/kmsg; exit 0; }
    touch $S/trying; sync; insmod $S/se1-off.ko; sleep 5; rm -f $S/trying; sync ;;
esac
