#!/bin/bash
# Step 0: install build tools and configure the PC (Linux Mint 22.x / Ubuntu 24.04).
source "$(dirname "$0")/env.sh"

. /etc/os-release
say "Detected: ${PRETTY_NAME:-unknown}"
case "${UBUNTU_CODENAME:-$VERSION_CODENAME}" in
  noble) ok "Ubuntu 24.04 base (Linux Mint 22.x) - supported" ;;
  *) echo "WARNING: only Linux Mint 22.x (Ubuntu 24.04 'noble') is tested. Continuing anyway." ;;
esac

say "Installing packages (needs your password)"
sudo apt-get update
sudo apt-get install -y \
  git curl wget unzip xz-utils bzip2 zstd cpio gzip python3 python3-pip \
  build-essential bc bison flex libssl-dev libelf-dev libncurses-dev dwarves pkg-config \
  clang lld llvm libclang-dev rustup \
  gcc-aarch64-linux-gnu libc6-dev-arm64-cross binutils-aarch64-linux-gnu device-tree-compiler \
  nbd-server erofs-utils e2fsprogs android-sdk-libsparse-utils \
  libusb-1.0-0-dev adb openjdk-17-jre-headless netcat-openbsd iproute2 ufw

say "Blocking the apple_mfi_fastcharge driver (it grabs the phone's USB link)"
echo "blacklist apple_mfi_fastcharge" | sudo tee /etc/modprobe.d/se1-no-mfi.conf >/dev/null
sudo modprobe -r apple_mfi_fastcharge 2>/dev/null || true
ok "/etc/modprobe.d/se1-no-mfi.conf"

say "Telling NetworkManager to leave the phone's USB network alone"
printf '[keyfile]\nunmanaged-devices=mac:02:00:00:00:00:02\n' | sudo tee /etc/NetworkManager/conf.d/se1-iphone.conf >/dev/null
sudo systemctl reload NetworkManager 2>/dev/null || true
ok "/etc/NetworkManager/conf.d/se1-iphone.conf (the boot script also runs nmcli as a backup)"

say "Writing the NBD server config (serves the Android partitions to the phone)"
A="$SE1_WORK/android15"
sudo mkdir -p /etc/nbd-server
sudo tee /etc/nbd-server/config >/dev/null << EOF2
[generic]
  user = root
  group = root
  allowlist = true
[system]
  exportname = $A/super/system.img
  readonly = true
[system_ext]
  exportname = $A/super/system_ext.img
  readonly = true
[product]
  exportname = $A/super/product.img
  readonly = true
[vendor]
  exportname = $A/super/vendor.img
  readonly = true
[system_dlkm]
  exportname = $A/super/system_dlkm.img
  readonly = true
[userdata]
  exportname = $A/userdata.img
  readonly = false
EOF2
ok "/etc/nbd-server/config"

if sudo ufw status | grep -q "Status: active"; then
  say "Firewall is on - allowing the phone's network (172.16.42.0/24)"
  for p in 10809 5556; do sudo ufw allow from 172.16.42.0/24 to any port $p proto tcp; done
  ok "ufw rules added for ports 10809 (NBD) and 5556 (kernel log)"
fi

say "Setting up Rust (needed for the kernel's Binder driver)"
rustup default stable
rustup component add rust-src
export PATH="$HOME/.cargo/bin:$PATH"
command -v bindgen >/dev/null || cargo install --locked bindgen-cli
ok "rustc $(rustc --version | cut -d' ' -f2), bindgen $(bindgen --version | cut -d' ' -f2)"

say "Getting scrcpy (mirror + control the phone from the PC)"
mkdir -p "$SE1_WORK/tools"
if ! ls -d "$SE1_WORK"/tools/scrcpy-linux-x86_64-* >/dev/null 2>&1; then
  URL=$(curl -s https://api.github.com/repos/Genymobile/scrcpy/releases/latest | grep -o 'https://[^"]*scrcpy-linux-x86_64[^"]*\.tar\.gz' | head -1)
  [ -n "$URL" ] || fail "could not find the scrcpy download - get it from https://github.com/Genymobile/scrcpy/releases"
  curl -L "$URL" | tar xz -C "$SE1_WORK/tools"
fi
ok "scrcpy in $SE1_WORK/tools"

say "Host setup finished. Next: scripts/10-kernel.sh"
