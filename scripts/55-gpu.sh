#!/bin/bash
# Step 7b: build the GPU driver: OrchardLinux's Mesa (PowerVR Vulkan, Apple A9)
# with Android support from patches/mesa, using Google's Android NDK.
# Result: $SE1_WORK/gpu/vulkan.powervr.so, packed by scripts/60-initramfs.sh.
# Without this step Android still works, drawn by the CPU.
source "$(dirname "$0")/env.sh"
G="$SE1_WORK/gpu"; SDK="$SE1_WORK/android-sdk"; NDKV="27.2.12479018"
NDK="$SDK/ndk/$NDKV"; SRC="$G/mesa"; TOOLS="$G/host-tools"; SYS="$G/sysroot"; OUT="$G/build-android"
mkdir -p "$G"

say "Installing build tools (needs your password)"
sudo apt-get install -y ninja-build glslang-tools python3-mako python3-yaml python3-packaging bison flex \
  llvm-18-dev libclang-18-dev libclang-cpp18-dev libclc-18-dev libclc-18 libllvmspirvlib-18-dev \
  spirv-tools libdrm-dev libzstd-dev zlib1g-dev libexpat1-dev libelf-dev pkg-config
# Mesa needs meson 1.4 or newer; Ubuntu 24.04's own is older
MESON="$(command -v meson || true)"
if [ -z "$MESON" ] || [ "$(printf '1.4.0\n%s\n' "$("$MESON" --version)" | sort -V | head -1)" != "1.4.0" ]; then
  sudo apt-get install -y python3-venv
  python3 -m venv --system-site-packages "$G/venv" && "$G/venv/bin/pip" install -q 'meson>=1.4,<1.8'
  MESON="$G/venv/bin/meson"
fi
ok "meson $("$MESON" --version)"

if [ ! -d "$NDK" ]; then
  say "Downloading the Android NDK from Google (~700 MB; you accepted its licence in Step 6)"
  [ -x "$SDK/cmdline-tools/latest/bin/sdkmanager" ] || fail "run scripts/40-android-image.sh first"
  "$SDK/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$SDK" "ndk;$NDKV"
fi
CC="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
[ -x "$CC/aarch64-linux-android35-clang" ] || fail "NDK compiler not found in $CC"

if [ ! -d "$SRC/.git" ]; then
  say "Downloading Mesa (OrchardLinux, commit ${SE1_MESA_COMMIT:0:12})"
  git init -q "$SRC"
  git -C "$SRC" remote add origin "$SE1_MESA_REPO"
  git -C "$SRC" fetch --depth 1 origin "$SE1_MESA_COMMIT"
  git -C "$SRC" checkout -q FETCH_HEAD
fi
apply_patches "$SRC" "$SE1_REPO"/patches/mesa/*.patch

if [ ! -x "$TOOLS/bin/pco_clc" ]; then
  say "Building Mesa's shader tools for this PC (stage 1 of 2)"
  rm -rf "$G/build-host"
  "$MESON" setup "$G/build-host" "$SRC" -Dprefix="$TOOLS" -Dbuildtype=debugoptimized \
    -Dplatforms= -Dgallium-drivers= -Dvulkan-drivers=imagination -Dllvm=enabled \
    -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dprecomp-compiler=enabled -Dinstall-precomp-compiler=true \
    -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dopengl=false > "$G/host-setup.log" ||
    { tail -20 "$G/host-setup.log"; fail "shader tools: setup failed"; }
  ninja -C "$G/build-host" install > "$G/host-build.log" || { tail -30 "$G/host-build.log"; fail "shader tools: build failed"; }
fi
export PATH="$TOOLS/bin:$PATH"
for t in mesa_clc vtn_bindgen2 pco_clc pdsc_precomp; do [ -x "$TOOLS/bin/$t" ] || fail "$t was not built"; done
ok "shader tools"

cat > "$G/android.cross" <<EOF2
[binaries]
c = '$CC/aarch64-linux-android35-clang'
cpp = ['$CC/aarch64-linux-android35-clang++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '-static-libstdc++']
ar = '$CC/llvm-ar'
strip = '$CC/llvm-strip'
pkg-config = ['env', 'PKG_CONFIG_LIBDIR=$G/pkgconfig:$SYS/lib/pkgconfig', '/usr/bin/pkg-config']
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
EOF2
mkdir -p "$G/pkgconfig"
printf 'Name: zlib\nDescription: zlib from the NDK\nVersion: 1.3\nLibs: -lz\nCflags:\n' > "$G/pkgconfig/zlib.pc"

if [ ! -f "$SYS/lib/libdrm.a" ]; then
  say "Building libdrm for Android"
  cd "$G"
  URL=$(sed -n 's/^source_url = //p' "$SRC/subprojects/libdrm.wrap"); SUM=$(sed -n 's/^source_hash = //p' "$SRC/subprojects/libdrm.wrap")
  F=$(basename "$URL"); curl -fsSL "$URL" -o "$F"
  echo "$SUM  $F" | sha256sum -c - || fail "libdrm download is damaged"
  rm -rf libdrm-src && mkdir libdrm-src && tar xf "$F" -C libdrm-src --strip-components=1
  "$MESON" setup libdrm-build libdrm-src --cross-file android.cross -Dprefix="$SYS" -Dlibdir=lib -Ddefault_library=static \
    -Dbuildtype=release -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=disabled -Dvmwgfx=disabled \
    -Dtests=false -Dman-pages=disabled -Dcairo-tests=disabled -Dvalgrind=disabled > /dev/null
  ninja -C libdrm-build install > /dev/null
fi
ok "libdrm for Android"

say "Building the PowerVR driver for Android (stage 2 of 2)"
W="-Wno-error=unused-variable -Wno-error=unused-but-set-variable -Wno-error=unused-function -Wno-error=deprecated-declarations"
I="-I$SYS/include -I$SYS/include/libdrm"
# Android's 16 KB-page image refuses libraries laid out for 4 KB pages
L="-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
if [ ! -f "$OUT/build.ninja" ]; then
  "$MESON" setup "$OUT" "$SRC" --cross-file "$G/android.cross" -Dbuildtype=release \
    -Dplatforms=android -Dplatform-sdk-version=35 -Dandroid-stub=true -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers= -Dvulkan-drivers=imagination -Dllvm=disabled -Dmesa-clc=system -Dprecomp-compiler=system \
    -Dvulkan-layers= -Dtools= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dopengl=false \
    "-Dc_args=$I $W -Wno-error=incompatible-pointer-types-discards-qualifiers -Wno-error=sometimes-uninitialized" \
    "-Dcpp_args=$I $W" "-Dc_link_args=$L" "-Dcpp_link_args=$L" > "$G/android-setup.log" ||
    { tail -20 "$G/android-setup.log"; fail "driver: setup failed"; }
fi
SO="$OUT/src/imagination/vulkan/libvulkan_powervr_mesa.so"
ninja -C "$OUT" src/imagination/vulkan/libvulkan_powervr_mesa.so > "$G/android-build.log" ||
  { grep -E -A4 'error:|FAILED' "$G/android-build.log" | head -40; fail "driver: build failed"; }
if readelf -lW "$SO" | grep LOAD | grep -qv 0x4000; then fail "the driver is not laid out for 16 KB pages"; fi
"$CC/llvm-strip" -o "$G/vulkan.powervr.so" "$SO"
ls -lh "$G/vulkan.powervr.so"
say "GPU driver done. Next: scripts/60-initramfs.sh"
