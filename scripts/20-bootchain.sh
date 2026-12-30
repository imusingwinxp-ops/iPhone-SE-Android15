#!/bin/bash
# Step 2: build m1n1 (bootloader that starts Linux) and pongoterm (sends files to PongoOS over USB).
source "$(dirname "$0")/env.sh"
mkdir -p "$SE1_WORK/boot" && cd "$SE1_WORK/boot"

say "m1n1 (OrchardLinux fork, injects touch/Wi-Fi/BT syscfg calibration into DTB)"
[ -d m1n1-src ] || git clone --depth 1 --recursive https://github.com/OrchardLinux/m1n1 m1n1-src
export PATH="$HOME/.cargo/bin:$PATH"
rustup target add aarch64-unknown-none-softfloat
make -C m1n1-src -j"$(nproc)" ARCH=aarch64-linux-gnu-
cp m1n1-src/build/m1n1.bin m1n1.bin
ok "m1n1.bin"

say "pongoterm (from checkra1n/pongoOS)"
[ -d pongoOS ] || git clone --depth 1 https://github.com/checkra1n/pongoOS
cc -O2 -o pongoterm pongoOS/scripts/pongoterm.c -DUSE_LIBUSB=1 $(pkg-config --cflags --libs libusb-1.0) -lpthread
ok "pongoterm"

say "Bootchain done. Next: scripts/30-busybox.sh"
