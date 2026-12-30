# shellcheck shell=bash
# Shared settings for all iphone-se-android15 scripts. Sourced, not run.
# Change SE1_WORK before running anything if you want the work folder elsewhere.
set -euo pipefail
SE1_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SE1_WORK="${SE1_WORK:-$HOME/se1-work}"
SE1_KSRC="$SE1_WORK/linux"            # kernel source
SE1_KBUILD="$SE1_WORK/kernel-build"   # kernel build output
SE1_TOUCH="${SE1_TOUCH:-0}"           # 1 = also apply the (experimental, non-working) touch patches
SE1_HOOLOCK_COMMIT="5655bf06d620ca87dbd1b1e98fb1f19bc7cf15f7"   # HoolockLinux/linux, branch hoolock
SE1_BOOTARGS='console=tty0 rdinit=/init panic=0 loglevel=4 printk.devkmsg=on log_buf_len=8M se1.android=1 androidboot.selinux=permissive androidboot.hardware=ranchu androidboot.init_fatal_panic=true'
mkdir -p "$SE1_WORK"
say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m    OK: %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
