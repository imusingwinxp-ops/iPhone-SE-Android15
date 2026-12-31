# shellcheck shell=bash
# Shared settings for all iphone-se-android15 scripts. Sourced, not run.
# Change SE1_WORK before running anything if you want the work folder elsewhere.
set -euo pipefail
SE1_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SE1_WORK="${SE1_WORK:-$HOME/se1-work}"
SE1_KSRC="$SE1_WORK/linux"            # kernel source
SE1_KBUILD="$SE1_WORK/kernel-build"   # kernel build output
SE1_FW="$SE1_WORK/firmware"           # extracted peripheral firmwares (from scripts/15-firmware.sh)
SE1_BOARD="${SE1_BOARD:-n69}"         # n69 (TSMC s8003) or n69u (Samsung s8000)
case "$SE1_BOARD" in
  n69)  SE1_DTB="s8003-n69.dtb" ;;
  n69u) SE1_DTB="s8000-n69u.dtb" ;;
  *)    echo "ERROR: unsupported SE1_BOARD='$SE1_BOARD' (expected n69 or n69u)" >&2; exit 1 ;;
esac
SE1_KERNEL_REPO="https://github.com/OrchardLinux/linux"
SE1_ORCHARD_COMMIT="2348f4003bd6a3d80d5457573fd1dd8c7cb46113"   # OrchardLinux/linux (v7.4, main)
SE1_MESA_REPO="https://github.com/OrchardLinux/mesa"
SE1_MESA_COMMIT="f53b4fc9ccf1c7612dab2c8ba891bd64c1566d15"     # OrchardLinux/mesa (27.0.0-devel, PowerVR on the A9)
SE1_BOOTARGS='console=tty0 rdinit=/init panic=0 loglevel=4 printk.devkmsg=on log_buf_len=8M firmware_class.path=/odm/firmware powervr.exp_hw_support=1 se1.android=1 androidboot.selinux=permissive androidboot.hardware=ranchu androidboot.init_fatal_panic=true'
mkdir -p "$SE1_WORK"
say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m    OK: %s\033[0m\n' "$*"; }
# apply_patches <git folder> <patch>...: applies each one once, so it is safe to re-run after an update
apply_patches() {
  local dir="$1" p; shift
  for p in "$@"; do
    if git -C "$dir" apply --reverse --check "$p" 2>/dev/null; then ok "$(basename "$p") (already applied)"
    elif git -C "$dir" apply "$p"; then ok "$(basename "$p")"
    else fail "$(basename "$p") does not fit the source in $dir"; fi
  done
}
fail() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
