#!/bin/bash
# Step 5: take the software-graphics pieces out of a Cuttlefish build and adapt them to Android 15:
#   SwiftShader Vulkan APEX, minigbm gralloc APEX + mapper, drm_hwcomposer APEX.
# Usage: scripts/50-graphics.sh /path/to/aosp_cf_arm64_only_phone-img-XXXXXXXX.zip
source "$(dirname "$0")/env.sh"
CF_ZIP="${1:-}"
[ -f "$CF_ZIP" ] || fail "usage: $0 /path/to/aosp_cf_arm64_only_phone-img-<build>.zip  (see README step 6)"
W="$SE1_WORK/cf"
OUT="$SE1_WORK/graphics"
rm -rf "$W" && mkdir -p "$W/parts" "$OUT"
[ -d "$SE1_WORK/lpunpack" ] || git clone --depth 1 https://github.com/unix3dgforce/lpunpack "$SE1_WORK/lpunpack"

# extract a filesystem image (erofs or ext4) into a folder, without root
extract_fs() {
  local img="$1" dst="$2"; mkdir -p "$dst"
  if [ "$(od -An -tx4 -j1024 -N4 "$img" | tr -d ' ')" = "e0f5e1e2" ]; then
    fsck.erofs --extract="$dst" --no-preserve "$img" >/dev/null
  elif [ "$(od -An -tx2 -j1080 -N2 "$img" | tr -d ' ')" = "ef53" ]; then
    local n
    for n in $(debugfs -R "ls -p /" "$img" 2>/dev/null | awk -F/ '$6!="." && $6!=".." && $6!="" {print $6}'); do
      debugfs -R "rdump /$n $dst" "$img" >/dev/null 2>&1
    done
  else
    fail "$img is neither erofs nor ext4"
  fi
}

say "Unpacking super.img from the Cuttlefish zip"
unzip -o -q "$CF_ZIP" super.img -d "$W"
python3 "$SE1_WORK/lpunpack/lpunpack.py" -p vendor_a "$W/super.img" "$W/parts" 2>/dev/null || true
[ -f "$W/parts/vendor_a.img" ] || python3 "$SE1_WORK/lpunpack/lpunpack.py" -p vendor "$W/super.img" "$W/parts"
VIMG=$(ls "$W"/parts/vendor*.img | head -1)
[ -f "$VIMG" ] || fail "no vendor partition found in super.img"
rm -f "$W/super.img"
extract_fs "$VIMG" "$W/vendor"
ok "vendor extracted"

say "Finding the APEXes"
cd "$W/vendor/apex" 2>/dev/null || fail "no vendor/apex folder in this Cuttlefish build"
for f in *.capex; do
  if [ -f "$f" ]; then unzip -p "$f" original_apex > "${f%.capex}.apex"; fi
done
ls *.apex
pick() { ls *.apex | grep -iE "$1" | head -1 || true; }
VULKAN=$(pick 'vulkan.*(pastel|swiftshader)')
if [ -z "$VULKAN" ]; then VULKAN=$(pick 'vulkan'); fi
GRALLOC=$(pick 'gralloc')
DRMHWC=$(pick 'drm')
for v in VULKAN GRALLOC DRMHWC; do [ -n "${!v}" ] || fail "could not find the $v APEX (list above)"; ok "$v = ${!v}"; done

say "Patching the APEXes for Android 15"
python3 "$SE1_REPO/tools/patch_apex.py" "$VULKAN"  "$OUT/vulkan.apex"
python3 "$SE1_REPO/tools/patch_apex.py" "$GRALLOC" "$OUT/gralloc.apex"
python3 "$SE1_REPO/tools/patch_apex.py" "$DRMHWC"  "$OUT/drmhwc.apex" --drmhwc

say "Preparing the minigbm mapper and its libraries"
unzip -p "$GRALLOC" apex_payload.img > "$W/gralloc_payload.img"
extract_fs "$W/gralloc_payload.img" "$W/gralloc_payload"
rm -rf "$OUT/gfx"
python3 "$SE1_REPO/tools/qrename.py" "$W/gralloc_payload" "$W/vendor" --out "$OUT/gfx"

rm -rf "$W/parts" "$W/gralloc_payload.img"
ls -lh "$OUT" "$OUT/gfx/hw" "$OUT/gfx/odm"
say "Graphics done. Next: scripts/55-gpu.sh (GPU driver) and then scripts/60-initramfs.sh"
