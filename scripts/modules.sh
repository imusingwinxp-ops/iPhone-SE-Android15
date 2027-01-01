# shellcheck shell=bash
# Shared by 75-sound.sh and 80-vibration.sh: building a module for the kernel that is running on the
# phone, without rebuilding that kernel. Sourced after env.sh, not run.
set -E
ML="$SE1_WORK/modules"; MK="$ML/kernel"; MLOG="$ML/build.log"; LV="${SE1_LLVM:-1}"
PS=/data/se1/playstore          # android.sh adds the folders listed in "dirs" here to Google's read-only ones
export ANDROID_SERIAL=172.16.42.1:5555
trap 'echo "STOPPED at line $LINENO of $(basename "$0")" >&2' ERR
mkdir -p "$ML"
stop() { trap - ERR; fail "$*"; }
a() { timeout 60 adb shell "$@" </dev/null 2>&1 | tr -d '\r'; }
connect() {
  timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
  [ "$(a 'getprop sys.boot_completed' || true)" = 1 ] || stop "Android must be on and connected"
  timeout 15 adb root >/dev/null 2>&1 || true; sleep 4; timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
}
phone_kernel() {   # sets REL and fetches the running kernel's own settings
  REL=$(a 'uname -r')
  timeout 60 adb exec-out cat /proc/config.gz > "$ML/phone-config.gz" || true
  gzip -t "$ML/phone-config.gz" || stop "could not read the kernel settings from the phone"
}
has() { zcat "$ML/phone-config.gz" | grep "^CONFIG_$1=y" >/dev/null; }     # not grep -q: pipefail
need() { for c in "$@"; do has "$c" || stop "the kernel on the phone has no $c: re-run Step 3 and Step 8"; done; }
prepare() {        # a kernel source tree set up exactly like the running kernel
  mkdir -p "$MK"; : > "$MLOG"; zcat "$ML/phone-config.gz" > "$MK/.config"
  "$SE1_KSRC/scripts/config" --file "$MK/.config" -d RUST      # not needed for these, and slow to prepare
  make -C "$SE1_KSRC" O="$MK" ARCH=arm64 LLVM="$LV" olddefconfig >> "$MLOG" 2>&1 || stop "see $MLOG"
  make -C "$SE1_KSRC" O="$MK" ARCH=arm64 LLVM="$LV" KERNELRELEASE="$REL" -j"$(nproc)" modules_prepare >> "$MLOG" 2>&1 || { tail -8 "$MLOG"; stop "could not prepare the kernel source, see $MLOG"; }
}
build_module() {   # $1 folder with the sources, $2 name of the module
  make -C "$SE1_KSRC" O="$MK" M="$1" ARCH=arm64 LLVM="$LV" KERNELRELEASE="$REL" KBUILD_MODPOST_WARN=1 modules >> "$MLOG" 2>&1 || { grep error "$MLOG" | head; stop "$2 did not build, see $MLOG"; }
  grep -aq "vermagic=$REL " "$1/$2.ko" || stop "$2 is not for the kernel on the phone ($REL)"
  STRIP=$(command -v llvm-strip || ls /usr/bin/llvm-strip-* 2>/dev/null | head -1) || true
  [ -z "$STRIP" ] || "$STRIP" -g "$1/$2.ko"
  ok "$2.ko ($(du -h "$1/$2.ko" | cut -f1))"
}
# small programs for Android that need no C library
tiny() { aarch64-linux-gnu-gcc -O2 -nostdlib -ffreestanding -fno-stack-protector -fno-builtin -mno-outline-atomics -s "$@"; }
install_rc() {     # $1 .rc file: Android's init reads it at every boot
  D=$(a 'for d in product/etc/init system_ext/etc/init; do [ -d /$d ] && { echo $d; break; }; done' | head -1) || true
  [ -n "$D" ] || stop "no start-up folder found on the phone"
  N=$(basename "$1"); a "mkdir -p $PS/$D"; timeout 30 adb push "$1" "$PS/$D/$N" | tail -1
  a "chmod 755 $PS; d=$D; while :; do chmod 755 $PS/\$d; case \$d in */*) d=\${d%/*} ;; *) break ;; esac; done; chmod 644 $PS/$D/$N
grep -qw $D $PS/dirs 2>/dev/null || echo \"\$(cat $PS/dirs 2>/dev/null) $D\" > $PS/dirs; sync"
}
