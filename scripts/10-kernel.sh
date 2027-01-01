#!/bin/bash
# Step 1: fetch OrchardLinux/linux (v7.4, includes A9 CRC32 emulation and working
# s8003-n69 / s8000-n69u device trees for touch, battery/charger, Wi-Fi, BT and audio),
# apply the Android simpledrm compatibility patch, and build Image.gz + device trees.
# Takes 1-3 hours on a small PC. Safe to re-run (continues an interrupted build).
source "$(dirname "$0")/env.sh"
export PATH="$HOME/.cargo/bin:$PATH"

if [ ! -d "$SE1_KSRC/.git" ]; then
  say "Downloading OrchardLinux/linux kernel source (commit ${SE1_ORCHARD_COMMIT:0:12}, ~250 MB)"
  git init -q "$SE1_KSRC"
  git -C "$SE1_KSRC" remote add origin "$SE1_KERNEL_REPO"
  git -C "$SE1_KSRC" fetch --depth 1 origin "$SE1_ORCHARD_COMMIT"
  git -C "$SE1_KSRC" checkout -q FETCH_HEAD
fi

cd "$SE1_KSRC"
say "Applying iphone-se-android15 kernel patches"
apply_patches "$SE1_KSRC" "$SE1_REPO"/patches/kernel/*.patch

say "Configuring ($SE1_BOARD -> $SE1_DTB)"
mkdir -p "$SE1_KBUILD"
[ -f "$SE1_KBUILD/.config" ] || cp "$SE1_REPO/configs/kernel.config" "$SE1_KBUILD/.config"

# Enable OrchardLinux/linux n69/n69u hardware drivers built-in (monolithic kernel
# for the BusyBox RAM initramfs) while keeping simpledrm ("vkms") for Android.
"$SE1_KSRC/scripts/config" --file "$SE1_KBUILD/.config" \
  --enable CONFIG_I2C_APPLE \
  --enable CONFIG_SPI_APPLE \
  --enable CONFIG_PINCTRL_APPLE_GPIO \
  --enable CONFIG_MFD_SIMPLE_MFD_I2C \
  --enable CONFIG_REGULATOR_FIXED_VOLTAGE \
  --enable CONFIG_GPIO_APPLE_D2365 \
  --enable CONFIG_RTC_DRV_APPLE_PMIC \
  --enable CONFIG_INPUT_TOUCHSCREEN \
  --enable CONFIG_TOUCHSCREEN_APPLE_Z2 \
  --enable CONFIG_BATTERY_BQ27XXX \
  --disable CONFIG_BATTERY_BQ27XXX_I2C \
  --enable CONFIG_MFD_SN2400 \
  --enable CONFIG_MUX_SN2400 \
  --enable CONFIG_CHARGER_APPLE_SN2400 \
  --enable CONFIG_APPLE_TRISTAR_CHARGER \
  --enable CONFIG_PCIE_APPLE_H9P \
  --enable CONFIG_PCI_PWRCTRL_APPLE_WIFI \
  --enable CONFIG_APPLE_T8010_WLAN \
  --enable CONFIG_BRCMFMAC \
  --enable CONFIG_BRCMFMAC_PCIE \
  --enable CONFIG_BRCMDBG \
  --disable CONFIG_FW_LOADER_USER_HELPER_FALLBACK \
  --disable CONFIG_FW_LOADER_USER_HELPER \
  --enable CONFIG_BT_HCIUART \
  --enable CONFIG_BT_HCIUART_SERDEV \
  --enable CONFIG_BT_HCIUART_H4 \
  --enable CONFIG_BT_HCIUART_BCM \
  --enable CONFIG_APPLE_SIO \
  --enable CONFIG_APPLE_SIO_DMA \
  --enable CONFIG_APPLE_SIO_RTKIT_DMA \
  --enable CONFIG_COMMON_CLK_APPLE_NCO \
  --enable CONFIG_SND_SOC_APPLE_S8000_MCA \
  --enable CONFIG_SND_SOC_CS35L19 \
  --enable CONFIG_SND_SOC_CS42L71 \
  --enable CONFIG_REGULATOR \
  --enable CONFIG_REGULATOR_APPLE_PMIC_TOUCH \
  --enable CONFIG_COMMON_CLK_APPLE_T8010_TOUCH \
  --enable CONFIG_APPLE_S8003_THERMAL \
  --enable CONFIG_SOUND \
  --enable CONFIG_SND \
  --enable CONFIG_SND_SOC \
  --enable CONFIG_WLAN \
  --enable CONFIG_WLAN_VENDOR_BROADCOM \
  --enable CONFIG_CFG80211 \
  --enable CONFIG_BRCMUTIL \
  --enable CONFIG_PCI_PWRCTRL \
  --enable CONFIG_APPLE_RTKIT \
  --enable CONFIG_DRM_POWERVR \
  --enable CONFIG_DRM_POWERVR_APPLE \
  --enable CONFIG_PM_DEVFREQ \
  --enable CONFIG_DEVFREQ_GOV_SIMPLE_ONDEMAND \
  --enable CONFIG_DEVFREQ_THERMAL \
  --enable CONFIG_CPU_THERMAL \
  --enable CONFIG_CPU_FREQ_THERMAL \
  --disable CONFIG_IP_NF_MATCH_ECN \
  --disable CONFIG_NETFILTER_XT_MATCH_ECN \
  --disable CONFIG_DRM_APPLE_ADBE
# (ECN match: xt_ecn.c does not build in this OrchardLinux revision; Android does not need it)

# The firmware "user helper" must stay off: with it, the Wi-Fi driver misses its firmware at boot and the
# chip then crashes in a loop until the next restart.

# DEVFREQ_THERMAL and CPU_THERMAL slow the chip down when it gets hot. Do not build without them:
# the A9 reaches its critical temperature within minutes of GPU load otherwise.
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 olddefconfig >/dev/null
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 rustavailable || fail "Rust toolchain not usable - re-run scripts/00-host-setup.sh"
for c in CONFIG_ARM64_16K_PAGES CONFIG_ANDROID_BINDER_IPC_RUST CONFIG_BLK_DEV_NBD CONFIG_PM_WAKELOCKS CONFIG_IP_MULTIPLE_TABLES CONFIG_TOUCHSCREEN_APPLE_Z2 CONFIG_REGULATOR_APPLE_PMIC_TOUCH CONFIG_COMMON_CLK_APPLE_T8010_TOUCH CONFIG_CHARGER_APPLE_SN2400 CONFIG_BRCMFMAC CONFIG_SND_SOC CONFIG_DRM_POWERVR_APPLE CONFIG_DEVFREQ_THERMAL CONFIG_CPU_THERMAL CONFIG_ZRAM; do
  grep -q "^$c=y" "$SE1_KBUILD/.config" && ok "$c" || fail "$c is not enabled after olddefconfig"
done

if grep -q "^CONFIG_FW_LOADER_USER_HELPER" "$SE1_KBUILD/.config"; then fail "CONFIG_FW_LOADER_USER_HELPER is still on (Wi-Fi would not work)"; fi

say "Building (this is the long part; it uses all CPU cores)"
make O="$SE1_KBUILD" ARCH=arm64 LLVM=1 -j"$(nproc)" Image.gz dtbs
ls -lh "$SE1_KBUILD/arch/arm64/boot/Image.gz" "$SE1_KBUILD/arch/arm64/boot/dts/apple/$SE1_DTB"
say "Kernel done. Next: scripts/15-firmware.sh (optional, for touch/Wi-Fi/BT/audio) and scripts/20-bootchain.sh"
