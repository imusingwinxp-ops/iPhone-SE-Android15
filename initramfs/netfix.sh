#!/system/bin/sh
while true; do
  ip rule show priority 98 | grep -q 172.16.42 || ip rule add from 172.16.42.1 lookup main priority 98
  ip rule show priority 99 | grep -q 172.16.42 || ip rule add to 172.16.42.0/24 lookup main priority 99
  grep -q se1_nosleep /sys/power/wake_lock 2>/dev/null || echo se1_nosleep > /sys/power/wake_lock
  [ "$(stat -c %a /dev/dri/card0 2>/dev/null)" = "666" ] || chmod 0666 /dev/dri/card0
  for b in /sys/class/backlight/*/brightness; do [ "$(stat -c %a $b 2>/dev/null)" = "666" ] || chmod 0666 $b; done
  sleep 5
done
