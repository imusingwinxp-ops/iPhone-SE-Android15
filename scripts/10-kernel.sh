#!/bin/bash
# Step 1: fetch the HoolockLinux kernel, apply this project's patches, build Image.gz + device trees.
# Takes 1-3 hours on a small PC. Safe to re-run (continues an interrupted build).
source "$(dirname "$0")/env.sh"
export PATH="$HOME/.cargo/bin:$PATH"

if [ ! -d "$SE1_KSRC/.git" ]; then
  say "Downloading HoolockLinux kernel source (commit ${SE1_HOOLOCK_COMMIT:0:12}, ~250 MB)"
  git init -q "$SE1_KSRC"
  git -C "$SE1_KSRC" remote add origin https://github.com/HoolockLinux/linux
  git -C "$SE1_KSRC" fetch --depth 1 origin "$SE1_HOOLOCK_COMMIT"
  git -C "$SE1_KSRC" checkout -q FETCH_HEAD
fi

cd "$SE1_KSRC"
if [ ! -f .se1-patched ]; then
  say "Applying iphone-se-android15 kernel patches"
  for p in "$SE1_REPO"/patches/kernel/0001-*.patch "$SE1_REPO"/patches/kernel/0002-*.patch; do
    git apply "$p" && ok "$(basename "$p")"
  done
  if [ "$SE1_TOUCH" = 1 ]; then
    say "SE1_TOUCH=1: applying the iPhone 6s SPI/touch series (modpunk/Omarchy-iPhone6s) + SE touch node"
    T="$SE1_WORK/omarchy-iphone6s"
    [ -d "$T" ] || git clone --depth 1 https://github.com/modpunk/Omarchy-iPhone6s "$T"
    for n in 0001 0002 0003 0005; do git apply "$T"/patches/touch/$n-*.patch && ok "6s touch $n"; done
    git apply "$SE1_REPO"/patches/kernel/0003-*.patch && ok "n69 touch node"
  fi
  touch .se1-patched
fi

say "Configuring"
mkdir -p "$SE1_KBUILD"
[ -f "$SE1_KBUILD/.config" ] || cp "$SE1_REPO/configs/kernel.config" "$SE1_KBUILD/.config"
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 olddefconfig >/dev/null
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 rustavailable || fail "Rust toolchain not usable - re-run scripts/00-host-setup.sh"
for c in CONFIG_ARM64_16K_PAGES CONFIG_ANDROID_BINDER_IPC_RUST CONFIG_BLK_DEV_NBD CONFIG_PM_WAKELOCKS CONFIG_IP_MULTIPLE_TABLES; do
  grep -q "^$c=y" "$SE1_KBUILD/.config" && ok "$c" || fail "$c is not enabled after olddefconfig"
done

say "Building (this is the long part; it uses all CPU cores)"
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 -j"$(nproc)" Image.gz dtbs
ls -lh "$SE1_KBUILD/arch/arm64/boot/Image.gz" "$SE1_KBUILD/arch/arm64/boot/dts/apple/s8003-n69.dtb"
say "Kernel done. Next: scripts/20-bootchain.sh"
