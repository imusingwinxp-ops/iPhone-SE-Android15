#!/bin/bash
# Step 4: download Google's Android 15 emulator image (16 KB pages) and split it into partitions.
# You will be asked to read and accept Google's Android SDK licence - nothing is accepted for you.
source "$(dirname "$0")/env.sh"
SDK="$SE1_WORK/android-sdk"
A="$SE1_WORK/android15"
IMG="system-images;android-35;google_apis_ps16k;arm64-v8a"
mkdir -p "$SDK" "$A"

if [ ! -x "$SDK/cmdline-tools/latest/bin/sdkmanager" ]; then
  say "Downloading Android SDK command-line tools from Google"
  cd "$SDK"
  wget -q --show-progress -O cmdline-tools.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
  rm -rf cmdline-tools/latest && mkdir -p cmdline-tools && unzip -q cmdline-tools.zip -d cmdline-tools
  mv cmdline-tools/cmdline-tools cmdline-tools/latest && rm cmdline-tools.zip
fi
SM="$SDK/cmdline-tools/latest/bin/sdkmanager --sdk_root=$SDK"

say "Google's SDK licence - read it and type y to accept (required to download the image)"
$SM --licenses
say "Downloading $IMG (~1.5 GB)"
$SM "$IMG"
SRC="$SDK/system-images/android-35/google_apis_ps16k/arm64-v8a"
[ -f "$SRC/system.img" ] || fail "system.img not found in $SRC"

say "Splitting the super image into partitions"
[ -d "$SE1_WORK/lpunpack" ] || git clone --depth 1 https://github.com/unix3dgforce/lpunpack "$SE1_WORK/lpunpack"
mkdir -p "$A/super"
python3 "$SE1_REPO/tools/unpack_super.py" "$SE1_WORK/lpunpack/lpunpack.py" "$SRC/system.img" "$A/super"
for p in system system_ext product vendor system_dlkm; do
  [ -f "$A/super/$p.img" ] || fail "partition $p.img missing after lpunpack"
  ok "$p.img ($(du -h "$A/super/$p.img" | cut -f1))"
done

if [ ! -f "$A/userdata.img" ]; then
  say "Creating an empty 8 GB /data image (sparse - uses little real space)"
  truncate -s 8G "$A/userdata.img"
  mkfs.ext4 -q -F -L userdata "$A/userdata.img"
fi
ok "userdata.img"
say "Next: download the Cuttlefish image (see README step 6), then scripts/50-graphics.sh"
