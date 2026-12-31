#!/bin/bash
# Step 6: build the initramfs and pack the boot file the phone receives:
#   m1n1 + boot arguments + device tree + kernel + initramfs  ->  boot/m1n1-android.bin
# Re-run this after any change to initramfs/ or after rebuilding the kernel.
source "$(dirname "$0")/env.sh"
G="$SE1_WORK/graphics"
ROOT="$SE1_WORK/initramfs-root"
BOOT="$SE1_WORK/boot"

for f in "$SE1_WORK/busybox/busybox-arm64" "$G/vulkan.apex" "$G/gralloc.apex" "$G/drmhwc.apex" \
         "$G/gfx/hw/mapper.minigbm.so" "$BOOT/m1n1.bin" \
         "$SE1_KBUILD/arch/arm64/boot/Image.gz" "$SE1_KBUILD/arch/arm64/boot/dts/apple/$SE1_DTB"; do
  [ -f "$f" ] || fail "missing $f - run the earlier steps first"
done

say "adb key (lets this PC use adb on the phone without a prompt)"
[ -f "$HOME/.android/adbkey.pub" ] || { adb start-server >/dev/null 2>&1; sleep 2; adb kill-server >/dev/null 2>&1 || true; }
[ -f "$HOME/.android/adbkey.pub" ] || adb keygen "$HOME/.android/adbkey" >/dev/null
ok "$HOME/.android/adbkey.pub"

say "Assembling initramfs"
rm -rf "$ROOT" && mkdir -p "$ROOT"/{bin,dev,proc,sys,tmp,gfx}
cp "$SE1_WORK/busybox/busybox-arm64" "$ROOT/bin/busybox" && ln -s busybox "$ROOT/bin/sh"
install -m 0755 "$SE1_REPO/initramfs/init"       "$ROOT/init"
install -m 0755 "$SE1_REPO/initramfs/android.sh" "$ROOT/bin/android.sh"
install -m 0755 "$SE1_REPO/initramfs/netfix.sh"  "$ROOT/netfix.sh"
install -m 0755 "$SE1_REPO/initramfs/se1-keepnet.sh" "$ROOT/bin/se1-keepnet.sh"
if [ -f "$SE1_WORK/gpu/vulkan.powervr.so" ]; then
  install -m 0644 "$SE1_WORK/gpu/vulkan.powervr.so" "$ROOT/vulkan.powervr.so"; ok "GPU driver included"
else
  echo "    no GPU driver (run scripts/55-gpu.sh): Android will be drawn by the CPU, which is slow"
fi
install -m 0644 "$SE1_REPO/initramfs/se1-net.rc" "$SE1_REPO/initramfs/mapper.minigbm.xml" "$ROOT/"
install -m 0644 "$G/vulkan.apex" "$G/gralloc.apex" "$G/drmhwc.apex" "$ROOT/"
cp -a "$G/gfx/." "$ROOT/gfx/"
install -m 0644 "$HOME/.android/adbkey.pub" "$ROOT/adb_keys"
if [ -d "$SE1_FW/lib/firmware" ]; then
  say "Bundling peripheral firmwares ($SE1_BOARD) into initramfs"
  mkdir -p "$ROOT/lib/firmware"
  cp -a "$SE1_FW/lib/firmware/." "$ROOT/lib/firmware/"
  ok "Bundled $(find "$ROOT/lib/firmware" -type f | wc -l) firmware files"
else
  say "No $SE1_FW/lib/firmware found (skipping peripheral firmwares; run scripts/15-firmware.sh for touch/Wi-Fi/BT/audio)"
fi

mkdir -p "$SE1_WORK/initramfs"
CPIO="$SE1_WORK/initramfs/initramfs.cpio"
(cd "$ROOT" && find . | cpio -o -H newc -R 0:0 --quiet > "$CPIO")
# add /dev/console INSIDE the same archive (a device node needs root to create on disk, so write it
# directly). It must not be a second, appended archive: m1n1 unpacks the initramfs itself and stops at
# the first archive's end - that silently dropped files here before.
python3 - "$CPIO" << 'PY'
import sys
p = sys.argv[1]; d = open(p, "rb").read()
t = d.rfind(b"070701", 0, d.rfind(b"TRAILER!!!"))          # header of the trailer entry
def ent(name, mode, rmaj=0, rmin=0, ino=1):
    n = name.encode() + b"\0"
    h = "070701" + "".join("%08X" % v for v in (ino, mode, 0, 0, 1, 0, 0, 0, 0, rmaj, rmin, len(n), 0))
    b = h.encode() + n
    return b + b"\0" * (-len(b) % 4)
out = d[:t] + ent("dev/console", 0o020600, 5, 1, ino=900002) + ent("TRAILER!!!", 0, ino=0)
open(p, "wb").write(out + b"\0" * (-len(out) % 512))
PY
gzip -9 < "$CPIO" > "$SE1_WORK/initramfs/initramfs.cpio.gz"
rm -f "$CPIO"
ok "initramfs.cpio.gz ($(du -h "$SE1_WORK/initramfs/initramfs.cpio.gz" | cut -f1))"

say "Packing the boot file ($SE1_BOARD -> $SE1_DTB)"
cat "$BOOT/m1n1.bin" <(echo "chosen.bootargs=$SE1_BOOTARGS") \
  "$SE1_KBUILD/arch/arm64/boot/dts/apple/$SE1_DTB" \
  "$SE1_KBUILD/arch/arm64/boot/Image.gz" \
  "$SE1_WORK/initramfs/initramfs.cpio.gz" > "$BOOT/m1n1-android.bin"
ls -lh "$BOOT/m1n1-android.bin"
say "Ready to boot - see README step 8"
