#!/bin/sh
# iphone-se-android15: runs inside the initramfs (BusyBox) before Android init.
# Connects the Android partitions served by the PC over NBD (USB network),
# builds device-mapper devices, mounts them at /newroot and adds the graphics
# pieces (SwiftShader/ANGLE, minigbm gralloc, drm_hwcomposer).
H=172.16.42.2
R=/newroot
S=/stage
LDP=/system/lib64/bootstrap:/system/lib64
PARTS="system system_ext product vendor system_dlkm"
echo "ANDROID: waiting for PC at $H"
until ping -c1 -W1 $H >/dev/null 2>&1; do sleep 1; done
n=0
for p in $PARTS; do
  nbd-client -N $p $H 10809 /dev/nbd$n &
  n=$((n+1))
done
for n in 0 1 2 3 4; do
  i=0
  until [ "$(cat /sys/block/nbd$n/size 2>/dev/null)" -gt 0 ] 2>/dev/null; do
    i=$((i+1))
    [ $i -gt 30 ] && { echo "ANDROID: nbd$n did not connect"; exit 1; }
    sleep 1
  done
done
echo "ANDROID: all 5 partitions connected"

ln -sf mapper/control /dev/device-mapper
mkdir -p $S
nbd-client -N system $H 10809 /dev/nbd5 &
i=0
until [ "$(cat /sys/block/nbd5/size 2>/dev/null)" -gt 0 ] 2>/dev/null; do
  i=$((i+1))
  [ $i -gt 30 ] && { echo "ANDROID: nbd5 did not connect"; exit 1; }
  sleep 1
done
mount -o ro /dev/nbd5 $S || exit 1
mount -t devtmpfs devtmpfs $S/dev
mount -t proc proc $S/proc
n=0
for p in $PARTS; do
  SZ=$(cat /sys/block/nbd$n/size)
  LD_LIBRARY_PATH=$LDP chroot $S /system/bin/bootstrap/linker64 /system/bin/dmctl create $p -ro linear 0 $SZ /dev/nbd$n 0 \
    || { echo "ANDROID: dmctl failed for $p"; umount $S/proc; umount $S/dev; umount $S; exit 1; }
  n=$((n+1))
done
umount $S/proc
umount $S/dev
umount $S
echo "ANDROID: device-mapper partitions created"

dmdev() {
  for d in /sys/block/dm-*; do
    [ "$(cat $d/dm/name 2>/dev/null)" = "$1" ] && { echo /dev/$(basename $d); return 0; }
  done
  return 1
}
# small read-ahead before anything is opened: big ones push useful files out of the 2 GB of memory
for q in /sys/block/nbd[0-6]/queue /sys/block/dm-*/queue; do echo 64 > $q/read_ahead_kb; done 2>/dev/null
SYS=$(dmdev system) || { echo "ANDROID: no dm device for system"; exit 1; }
mkdir -p $R
mount -o ro $SYS $R || exit 1
mount -o ro $(dmdev system_ext) $R/system_ext || exit 1
mount -o ro $(dmdev product) $R/product || exit 1
mount -o ro $(dmdev vendor) $R/vendor || exit 1
mount -t erofs -o ro $(dmdev system_dlkm) $R/system_dlkm || exit 1
mkdir -p /vapex_src
cp -a $R/vendor/apex/. /vapex_src/
mount -t tmpfs -o mode=0755 tmpfs $R/vendor/apex
cp -a /vapex_src/. $R/vendor/apex/
cp /vulkan.apex $R/vendor/apex/com.google.cf.vulkan.apex
chmod 0644 $R/vendor/apex/com.google.cf.vulkan.apex
rm -rf /vapex_src
echo "ANDROID: SwiftShader APEX added to /vendor/apex"
overlay() {
  mkdir -p /ov_src
  cp -a "$1/." /ov_src/
  mount -t tmpfs -o mode=0755 tmpfs "$1"
  cp -a /ov_src/. "$1/"
  rm -rf /ov_src
}
cp /gralloc.apex $R/vendor/apex/com.google.cf.gralloc.apex
chmod 0644 $R/vendor/apex/com.google.cf.gralloc.apex
cp /drmhwc.apex $R/vendor/apex/com.android.hardware.graphics.composer.drm_hwcomposer.apex
chmod 0644 $R/vendor/apex/com.android.hardware.graphics.composer.drm_hwcomposer.apex
overlay $R/vendor/lib64/hw
cp -a /gfx/hw/. $R/vendor/lib64/hw/
if [ -L $R/odm ]; then
  OT=$(readlink $R/odm)
  case "$OT" in /*) OD=$R$OT ;; *) OD=$R/$OT ;; esac
else
  OD=$R/odm
fi
echo "ANDROID: odm folder is $OD"
if [ -d $OD ]; then overlay $OD; else echo "ANDROID: WARNING $OD missing"; fi
[ -L $OD/lib64 ] && rm -f $OD/lib64
mkdir -p $OD/lib64
cp -a /gfx/odm/. $OD/lib64/
chmod 0644 $OD/lib64/*.so
echo "ANDROID: gralloc libraries placed in $OD/lib64"
overlay $R/system_ext/lib64
cp /gfx/hw/mapper.minigbm.so $R/system_ext/lib64/
cp /gfx/odm/*.so $R/system_ext/lib64/
chmod 0644 $R/system_ext/lib64/*.so
echo "ANDROID: mapper added to /system_ext/lib64 for drm_hwcomposer"
overlay $R/vendor/etc/init
rm -f $R/vendor/etc/init/android.hardware.graphics.allocator@3.0-service.ranchu.rc
rm -f $R/vendor/etc/init/hwc3.rc
cp /se1-net.rc $R/vendor/etc/init/se1-net.rc
rm -f $R/vendor/etc/init/rild_goldfish.rc  # emulator radio daemon busy-loops on real hardware
chmod 0644 $R/vendor/etc/init/se1-net.rc
for f in $(grep -lE "sensors-service.multihal|dlkm_loader" $R/vendor/etc/init/*.rc); do echo "ANDROID: disabling $f"; rm -f $f; done
overlay $R/vendor/etc/vintf/manifest
rm -f $R/vendor/etc/vintf/manifest/android.hardware.graphics.gralloc3.ranchu.xml
rm -f $R/vendor/etc/vintf/manifest/hwc3.xml
rm -f $R/vendor/etc/vintf/manifest/android.hardware.sensors-multihal.xml
cp /mapper.minigbm.xml $R/vendor/etc/vintf/manifest/mapper.minigbm.xml
chmod 0644 $R/vendor/etc/vintf/manifest/mapper.minigbm.xml
echo "ANDROID: minigbm gralloc installed, emulator gralloc disabled"
if [ -d /lib/firmware ]; then
  # /vendor is read-only; /odm ($OD) is our writable overlay and ueventd searches /odm/firmware.
  # Built-in drivers (touch, Bluetooth) already loaded theirs from /lib/firmware during early boot.
  mkdir -p $OD/firmware
  for d in /lib/firmware/*; do cp -r "$d" $OD/firmware/; done
  echo "ANDROID: peripheral firmwares installed into $OD/firmware ($(find $OD/firmware -type f | wc -l) of $(find /lib/firmware -type f | wc -l) files)" > /dev/kmsg
fi
nbd-client -N userdata $H 10809 /dev/nbd6 &
i=0
until [ "$(cat /sys/block/nbd6/size 2>/dev/null)" -gt 0 ] 2>/dev/null; do
  i=$((i+1))
  [ $i -gt 30 ] && { echo "ANDROID: userdata did not connect"; exit 1; }
  sleep 1
done
mount -t ext4 -o noatime /dev/nbd6 $R/data || { echo "ANDROID: userdata mount failed"; exit 1; }
echo "ANDROID: /data is on the PC disk"
for d in metadata mnt debug_ramdisk second_stage_resources; do
  mount -t tmpfs tmpfs $R/$d
done
mkdir -p $R/data/misc/adb
cp /adb_keys $R/data/misc/adb/adb_keys
chmod 0644 $R/data/misc/adb/adb_keys
printf "service.adb.tcp.port=5555\npersist.adb.tcp.port=5555\nro.hardware.vulkan=pastel\nro.vulkan.apex=com.google.cf.vulkan\npersist.graphics.egl=angle\nro.sf.lcd_density=320\nsys.use_memfd=true\n" > $R/data/local.prop
chmod 0644 $R/data/local.prop
mkdir -p $R/data/se1
cp -a /gfx $R/data/se1/gfx
cp /netfix.sh $R/data/se1/netfix.sh
# Extra files for Google's read-only folders, added with bind mounts (these need nothing special from
# the kernel). Always: a feature that makes Android start its USB service, because Settings > Battery
# crashes without it. Optional: the Play Store (scripts/70-playstore.sh), listed in the "dirs" file.
PS=$R/data/se1/playstore
mkdir -p $PS/product/etc/permissions; chmod 0755 $PS $PS/product $PS/product/etc $PS/product/etc/permissions
printf '<permissions>\n<feature name="android.hardware.usb.accessory"/>\n</permissions>\n' > $PS/product/etc/permissions/se1-features.xml
DIRS=$(cat $PS/dirs 2>/dev/null)
case " $DIRS " in *" product/etc/permissions "*) ;; *) DIRS="$DIRS product/etc/permissions" ;; esac
for d in $DIRS; do
  O=/se1_orig; mkdir -p $O
  [ -d $R/$d ] && mount -o bind $R/$d $O || { echo "se1: added: $d FAILED" > /dev/kmsg; continue; }
  mount -t tmpfs -o mode=0755 tmpfs $R/$d
  for e in $O/*; do
    n=${e##*/}
    if [ -e "$PS/$d/$n" ] || [ -c "$PS/$d/$n" ]; then continue; fi   # replaced or hidden below
    if [ -L "$e" ]; then cp -a "$e" "$R/$d/$n"
    elif [ -d "$e" ]; then mkdir "$R/$d/$n"; mount -o bind "$e" "$R/$d/$n"
    elif [ -f "$e" ]; then : > "$R/$d/$n"; mount -o bind "$e" "$R/$d/$n"; fi
  done
  for e in $PS/$d/*; do
    n=${e##*/}
    if [ -d "$e" ]; then mkdir "$R/$d/$n"; mount -o bind "$e" "$R/$d/$n"
    elif [ -f "$e" ]; then cp "$e" "$R/$d/$n"; chmod 0644 "$R/$d/$n"; fi
  done
  umount $O; echo "se1: added: $d ($(ls $R/$d | wc -l) entries)" > /dev/kmsg
done
rm -rf $R/data/se1/firmware; [ -d /lib/firmware ] && cp -r /lib/firmware $R/data/se1/firmware
chmod 0755 $R/data/se1/netfix.sh
# GPU driver (scripts/55-gpu.sh). netfix.sh renames it to .off if the display keeps crashing.
if [ -f /vulkan.powervr.so ] && [ ! -f $R/data/se1/vulkan.powervr.so.off ]; then
  cp /vulkan.powervr.so $R/data/se1/vulkan.powervr.so && chmod 0644 $R/data/se1/vulkan.powervr.so
  echo "se1: GPU driver installed" > /dev/kmsg
fi
mount -t devtmpfs devtmpfs $R/dev
mkdir -p $R/dev/pts $R/dev/socket
mount -t devpts devpts $R/dev/pts
mount -t proc proc $R/proc
mount -t sysfs sysfs $R/sys
mount -t selinuxfs selinuxfs $R/sys/fs/selinux 2>/dev/null
# se1: report as iPhone SE + hide emulator Settings overlay (bind mounts before Android init)
RR=${R:-/newroot}
mkdir -p $RR/data/se1/props
for f in system/build.prop system_ext/etc/build.prop product/etc/build.prop vendor/build.prop odm/etc/build.prop vendor/odm/etc/build.prop; do
  [ -f $RR/$f ] || continue
  c=$RR/data/se1/props/$(echo $f | tr / _)
  sed -e 's/^\(ro\.product\.[a-z_.]*model\)=.*/\1=iPhone SE/' -e 's/^\(ro\.product\.[a-z_.]*brand\)=.*/\1=Apple/' -e 's/^\(ro\.product\.[a-z_.]*manufacturer\)=.*/\1=Apple/' $RR/$f > $c
  mount -o bind $c $RR/$f && echo "se1: identity patched $f" > /dev/kmsg
done
OV=$RR/product/overlay/SettingsGoogle__sdk_gphone16k_arm64__auto_generated_rro_product.apk
if [ -f $OV ]; then : > $RR/data/se1/empty.apk; mount -o bind $RR/data/se1/empty.apk $OV && echo "se1: settings emulator overlay hidden" > /dev/kmsg; fi
# se1: no mobile radio - drop radio HALs from the vendor VINTF manifest; stop goldfish-logcat respawning
RR=${R:-/newroot}
mkdir -p $RR/data/se1/props
if [ -f $RR/vendor/etc/vintf/manifest.xml ]; then
  awk '/<hal[ >]/ {buf=$0; inhal=1; next}
       inhal {buf=buf "\n" $0; if ($0 ~ /<\/hal>/) {inhal=0; if (buf !~ /android\.hardware\.radio/) print buf}; next}
       {print}' $RR/vendor/etc/vintf/manifest.xml > $RR/data/se1/props/vendor_manifest.xml
  mount -o bind $RR/data/se1/props/vendor_manifest.xml $RR/vendor/etc/vintf/manifest.xml && echo "se1: radio HALs removed from vendor manifest" > /dev/kmsg
fi
if [ -f $RR/vendor/etc/init/hw/init.ranchu.rc ]; then
  awk '{print} /^service goldfish-logcat /{print "    oneshot"}' $RR/vendor/etc/init/hw/init.ranchu.rc > $RR/data/se1/props/init.ranchu.rc
  mount -o bind $RR/data/se1/props/init.ranchu.rc $RR/vendor/etc/init/hw/init.ranchu.rc && echo "se1: goldfish-logcat set oneshot" > /dev/kmsg
fi
echo "ANDROID: root filesystem ready"
exit 0
