#!/bin/bash
# Step 1.5 (optional, recommended): extract peripheral firmwares for iPhone SE
# (n69 / n69u) from Apple's official iOS 15.8.8 IPSW using the Orchard CLI.
# Produces:
#   - lib/firmware/apple/n69-fwstart.z2fw      (Z2 touchscreen)
#   - lib/firmware/apple/s8000-smartio.bin     (SmartIO audio DMA)
#   - lib/firmware/brcm/brcmfmac43452a3-pcie.* (BCM43452 A3 Wi-Fi)
#   - lib/firmware/brcm/BCM.apple,n69-*.hcd    (Bluetooth patchram)
# No Apple files are stored in this repository; Orchard downloads only the
# required slices directly from Apple's CDN and verifies every SHA-256.
source "$(dirname "$0")/env.sh"

export PATH="$HOME/.local/bin:$PATH"
ORCHARD_BIN="${ORCHARD_BIN:-$(command -v orchard || true)}"
if [ -z "$ORCHARD_BIN" ]; then
  say "Installing the OrchardLinux command line (third-party, from github.com/OrchardLinux/tools) into ~/.local/bin"
  curl -fsSL https://github.com/OrchardLinux/tools/releases/latest/download/install.sh -o /tmp/orchard-install.sh
  sh /tmp/orchard-install.sh --cli
  ORCHARD_BIN="$(command -v orchard || true)"
  [ -n "$ORCHARD_BIN" ] || fail "orchard CLI did not install - see https://github.com/OrchardLinux/tools"
fi
ok "$("$ORCHARD_BIN" --version)"

say "Extracting peripheral firmwares for $SE1_BOARD into $SE1_FW"
rm -rf "$SE1_FW"
"$ORCHARD_BIN" fw build --type peripheral --out "$SE1_FW" "$SE1_BOARD"

ls -lh "$SE1_FW/lib/firmware/apple/" "$SE1_FW/lib/firmware/brcm/" 2>/dev/null || true
ok "Peripheral firmwares ready in $SE1_FW (will be packed by scripts/60-initramfs.sh)"
