#!/system/bin/sh
D=/data/se1/vulkan.powervr.so
V=/apex/com.google.cf.vulkan/lib64/hw/vulkan.pastel.so
# Drivers reload their firmware after a reset: tell the kernel where it is now
[ -d /data/se1/firmware/brcm ] && printf /data/se1/firmware > /sys/module/firmware_class/parameters/path
# se1 memory: files come over USB and are slow to read again, compressed memory is fast. So compress
# idle apps early and keep files cached. zswap would compress everything a second time.
echo N > /sys/module/zswap/parameters/enabled
echo never > /sys/kernel/mm/transparent_hugepage/enabled   # one is 32 MB with 16 KB pages
if ! grep -q zram0 /proc/swaps && [ -e /sys/block/zram0/disksize ]; then
  Z=/dev/block/zram0; [ -e $Z ] || Z=/dev/zram0
  echo 1 > /sys/block/zram0/reset
  echo 2147483648 > /sys/block/zram0/disksize && mkswap $Z && swapon $Z
  echo 180 > /proc/sys/vm/swappiness; echo 0 > /proc/sys/vm/page-cluster
  echo "<4>se1: zram $(grep -c zram0 /proc/swaps)" > /dev/kmsg
fi
last=; n=0; t=0
while true; do
  # small read-ahead (64 KB), also for disks that Android adds while it starts
  if [ ${r:-0} -lt 24 ]; then r=$((${r:-0}+1)); for q in /sys/block/nbd[0-6]/queue /sys/block/dm-*/queue /sys/block/loop*/queue; do echo 64 > $q/read_ahead_kb; done 2>/dev/null; fi
  # adb gives root without asking: USB only, never over Wi-Fi
  for ipt in iptables ip6tables; do
    $ipt -w -C INPUT -i wlan0 -p tcp --dport 5555 -j DROP 2>/dev/null || $ipt -w -I INPUT -i wlan0 -p tcp --dport 5555 -j DROP
  done
  ip rule show priority 98 | grep -q 172.16.42 || ip rule add from 172.16.42.1 lookup main priority 98
  ip rule show priority 99 | grep -q 172.16.42 || ip rule add to 172.16.42.0/24 lookup main priority 99
  grep -q se1_nosleep /sys/power/wake_lock 2>/dev/null || echo se1_nosleep > /sys/power/wake_lock
  [ "$(stat -c %a /dev/dri/card0 2>/dev/null)" = "666" ] || chmod 0666 /dev/dri/card0
  for b in /sys/class/backlight/*/brightness; do [ "$(stat -c %a $b 2>/dev/null)" = "666" ] || chmod 0666 $b; done
  # GPU driver safety net: if the display keeps crashing after boot, go back to the CPU renderer
  if [ $t -lt 60 ] && [ -f $D ]; then
    t=$((t+1)); p=$(pidof surfaceflinger)
    [ -n "$p" ] && [ "$p" != "$last" ] && { last=$p; n=$((n+1)); }
    if [ $n -ge 5 ]; then
      echo "<4>se1: display crash loop, GPU driver switched off" > /dev/kmsg
      mv $D $D.off; umount $V; t=60
    fi
  fi
  sleep 5
done
