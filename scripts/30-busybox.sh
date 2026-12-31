#!/bin/bash
# Step 3: build a static arm64 BusyBox for the initramfs (shell, nbd-client, telnetd, switch_root, ...).
source "$(dirname "$0")/env.sh"
V=1.36.1
mkdir -p "$SE1_WORK/busybox" && cd "$SE1_WORK/busybox"
[ -f busybox-$V.tar.bz2 ] || wget -q --show-progress https://busybox.net/downloads/busybox-$V.tar.bz2
[ -d busybox-$V ] || tar xjf busybox-$V.tar.bz2
cd busybox-$V
make defconfig >/dev/null
sed -i -e 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' \
       -e 's/^CONFIG_TC=y/# CONFIG_TC is not set/' .config   # tc does not build against new kernel headers
make CROSS_COMPILE=aarch64-linux-gnu- oldconfig </dev/null >/dev/null
make CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)" >/dev/null
file busybox | grep -q 'ARM aarch64.*statically linked' || fail "busybox is not a static arm64 binary"
for a in nbd-client telnetd nc switch_root chroot ifconfig ping setsid cttyhack killall ip usleep; do
  ./busybox --list | grep -qx "$a" || fail "busybox applet missing: $a"
done
cp busybox "$SE1_WORK/busybox/busybox-arm64"
ok "static arm64 busybox with all needed applets"
say "Next: scripts/40-android-image.sh"
