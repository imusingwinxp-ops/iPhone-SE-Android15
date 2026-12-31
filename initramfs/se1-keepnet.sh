#!/debug_ramdisk/bin/sh
# Keeps the USB link (and so the NBD disks) reachable while Android starts.
# netd wipes the routing rules; everything used here is BusyBox in RAM, because
# reading any file from the disks would need the very link being repaired.
export PATH=/debug_ramdisk/bin
echo -1000 > /proc/self/oom_score_adj 2>/dev/null
IF=${1:-usb0}
echo "<4>se1: network keeper running from RAM" > /dev/kmsg
n=0
while true; do
  R=$(ip rule 2>/dev/null)
  case "$R" in *"98:"*172.16.42.1*) ;; *) ip rule add from 172.16.42.1 lookup main priority 98 2>/dev/null ;; esac
  case "$R" in *"99:"*172.16.42.0*) ;; *) ip rule add to 172.16.42.0/24 lookup main priority 99 2>/dev/null ;; esac
  n=$((n+1))
  if [ $n -ge 5 ]; then
    n=0
    case "$(ip addr show dev $IF 2>/dev/null)" in
      *172.16.42.1/*) ;;
      *) ifconfig $IF 172.16.42.1 netmask 255.255.255.0 up 2>/dev/null && echo "<4>se1: USB address restored" > /dev/kmsg ;;
    esac
    case "$(ip route show dev $IF 2>/dev/null)" in
      *172.16.42.0*) ;;
      *) ip route add 172.16.42.0/24 dev $IF src 172.16.42.1 2>/dev/null ;;
    esac
  fi
  usleep 200000
done
