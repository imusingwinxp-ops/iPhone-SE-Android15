# Android 15 on the iPhone SE (1st generation)

> [!WARNING]
> **Your warranty is now void.**
>
> I am not responsible for bricked devices, dead SD cards, thermonuclear war, or you getting fired because the alarm app failed. Please do some research if you have any concerns about features included in this project before trying it! **YOU** are choosing to make these modifications, and if you point the finger at me for messing up your device, I will laugh at you. Hard. A lot.

An experimental, **tethered, RAM-only** port of Android 15 to the original iPhone SE (2016, A9) using Checkm8.
Nothing is installed on the phone: it boots Linux and Android straight into memory over USB,
and the Android system itself is served from your PC. Reboot the phone and it is an iPhone again.

> [!NOTE]
> This project is paused for the near future. Please compile and use the latest version here until the next update arrives, which may take a few months.

<p align="center">
  <img src="docs/images/home-screen.jpg" width="260" alt="Android 15 home screen on an iPhone SE">
  <img src="docs/images/volume-buttons.jpg" width="260" alt="Volume buttons working">
  <img src="docs/images/about-android-15.jpg" width="300" alt="Settings showing Android version 15">
</p>

> ⚠️ **Read the [disclaimer](#legal-disclaimer) first.** This is a hobby research project, not a
> product. It is slow, it has no touchscreen yet, and you use it entirely at your own risk.

---

## Contents

1. [What works](#what-works)
2. [How it works](#how-it-works)
3. [What you need](#what-you-need)
4. [Step-by-step guide (Linux Mint 22)](#step-by-step-guide-linux-mint-22)
5. [Booting the phone](#booting-the-phone)
6. [Troubleshooting](#troubleshooting)
7. [Credits](#credits)
8. [Legal disclaimer](#legal-disclaimer)
9. [License](#license)

---

## What works

| Part | Status | Notes |
|---|---|---|
| Boot (checkm8 → PongoOS → m1n1 → Linux) | ✅ | tethered, from a PC, every boot |
| Android 15 (16 KB pages) to home screen | ✅ | about 5 minutes per boot |
| Display | ✅ | software rendering (SwiftShader + ANGLE) on the boot framebuffer |
| Buttons (power, home, volume, mute switch) | ✅ | |
| adb over USB networking | ✅ | `172.16.42.1:5555` |
| Control from the PC (mouse + keyboard) | ✅ | via [scrcpy](https://github.com/Genymobile/scrcpy) |
| Touchscreen | ❌ | driver work in progress, see [below](#touchscreen) |
| Battery / charging status, audio, Wi-Fi, Bluetooth, cameras, cellular | ❌ | no drivers yet |
| GPU acceleration | ❌ | everything is drawn by the CPU, so it is slow and gets warm |
| Storage on the phone | — | not used; Android's partitions and `/data` live on your PC |

<p align="center">
  <img src="docs/images/kernel-boot-log.jpg" width="200" alt="Linux kernel booting">
  <img src="docs/images/boot-animation.jpg" width="160" alt="Google boot animation">
  <img src="docs/images/pixel-is-starting.jpg" width="200" alt="Android first-boot screen">
  <img src="docs/images/status-bar.jpg" width="160" alt="Android status bar">
</p>

## How it works

```
 PC (Linux Mint)                                      iPhone SE (RAM only)
 ───────────────                                      ────────────────────
 turdusra1n  ── checkm8 bootrom exploit ───────────▶  PongoOS
 pongoterm   ── sends m1n1-android.bin ────────────▶  m1n1 → Linux kernel (HoolockLinux + patches)
                                                        └─ initramfs (BusyBox)
                                                             ├─ USB gadget: network (NCM) + serial
 nbd-server  ◀── Android partitions over USB network ──┤    ├─ nbd-client → device-mapper → /newroot
  (system, system_ext, product, vendor,               │    └─ adds graphics APEXes, switch_root
   system_dlkm, userdata)                              │
 adb / scrcpy ◀───────────── adb over TCP ─────────────└─ Android 15 init → home screen
```

* **Kernel:** [HoolockLinux](https://github.com/HoolockLinux/linux) (Linux for A7–A11 devices)
  with 16 KB pages, Rust Binder and Android options, plus small patches in
  [`patches/kernel`](patches/kernel):
  * CRC32 instruction emulation: the A9 lacks it, and Android 15's memory allocator uses it.
  * simpledrm changes so Android's buffers can be shown on the screen the bootloader set up.
* **Android:** Google's official *Android 15 emulator* system image (the 16 KB-page arm64 variant),
  downloaded by you from Google and split into partitions.
* **Graphics:** software Vulkan (SwiftShader), the minigbm buffer allocator and drm_hwcomposer,
  taken from an official AOSP *Cuttlefish* build and adapted to Android 15 by
  [`tools/patch_apex.py`](tools/patch_apex.py) and [`tools/qrename.py`](tools/qrename.py).
* **No Apple or Google files are included in this repository.** Every one is downloaded by you,
  from the official source, during setup.

## What you need

* An **iPhone SE (1st generation)**, model **iPhone8,4**, tested on the TSMC chip variant
  (`n69`). The Samsung variant (`n69u`) needs its own device tree file and is untested.
* A **USB-A to Lightning cable**. Some USB-C adapters and hubs break checkm8.
* A PC with **Linux Mint 22.x** (64-bit, Intel/AMD). Other Ubuntu 24.04-based systems should work.
  * **50 GB free disk space**: about 20 GB stays in use, the rest is temporary.
  * 8 GB RAM or more.
  * An internet connection for the downloads.
* **turdus merula** (free, from [sep.lol](https://sep.lol)), the tool that puts the phone into PongoOS.
* Time: the first build takes **2–4 hours**, mostly compiling the kernel. After that, booting takes about 10 minutes.

---

## Step-by-step guide (Linux Mint 22)

Open a terminal (**Menu → Terminal**). Each step is one block: copy the whole block, paste it
(**Ctrl+Shift+V**) and press Enter. Everything is built in `~/se1-work`. To use a different folder,
run `export SE1_WORK=/path/to/folder` in every terminal first.

### Step 1: Get this repository

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/imusingwinxp-ops/iPhone-SE-Android15 ~/iphone-se-android15
cd ~/iphone-se-android15
```

### Step 2: Install tools and set up the PC

Installs the compilers and tools, and configures four things:

* An **NBD server**: serves Android's partitions to the phone.
* **NetworkManager**: told to leave the phone's USB network alone.
* The **`apple_mfi_fastcharge`** driver: blocked, because it takes over the phone's USB.
* **Firewall rules**: only if your firewall is switched on.

It also installs Rust (needed for the kernel's Binder driver) and scrcpy.

```bash
cd ~/iphone-se-android15 && ./scripts/00-host-setup.sh
```

### Step 3: Build the kernel (the long one)

```bash
cd ~/iphone-se-android15 && ./scripts/10-kernel.sh
```

If it stops halfway (power cut, laptop lid), run it again and it carries on where it stopped.

### Step 4: Build m1n1 and pongoterm

```bash
cd ~/iphone-se-android15 && ./scripts/20-bootchain.sh
```

### Step 5: Build BusyBox

```bash
cd ~/iphone-se-android15 && ./scripts/30-busybox.sh
```

### Step 6: Download Android 15 (from Google)

The script shows **Google's Android SDK licence**. Read it, and type `y` to accept if you agree.
Nothing is accepted on your behalf.

```bash
cd ~/iphone-se-android15 && ./scripts/40-android-image.sh
```

### Step 7: Get the graphics parts (from an AOSP Cuttlefish build)

1. Open **[ci.android.com](https://ci.android.com)** in your browser.
2. Choose branch **`aosp-android-latest-release`** and find the target **`aosp_cf_arm64_only_phone`**
   (userdebug).
3. Open a green (successful) build, go to **Artifacts**, and download
   **`aosp_cf_arm64_only_phone-img-<build number>.zip`** (about 1–2 GB) into your **Downloads** folder.
   This project was tested with build **17174557**. Newer builds may need the tools adjusted.
   If the download only shows an XML "NoSuchKey" page, try another build, or click the file name
   directly instead of the download icon.

Then run:

```bash
cd ~/iphone-se-android15 && ./scripts/50-graphics.sh ~/Downloads/aosp_cf_arm64_only_phone-img-*.zip
```

### Step 8: Build the initramfs and the boot file

```bash
cd ~/iphone-se-android15 && ./scripts/60-initramfs.sh
```

This creates `~/se1-work/boot/m1n1-android.bin`, which the phone boots. Re-run this step whenever
you change anything in `initramfs/` or rebuild the kernel.

### Step 9: Get turdus merula

Download the **Linux** version from [sep.lol](https://sep.lol), extract it into your home folder,
and follow its own guide to get the phone into **DFU mode**. If you already boot iOS tethered with
turdus merula, you have everything you need; keep using your `block/…` file as shown below.

---

## Booting the phone

You need **four terminal windows**. Do it in this order every time.

**Put the phone in DFU mode:** connect it to the PC. Hold **Power + Home** for 8 seconds, then let go
of **Power** but keep holding **Home** for another 8 seconds. The screen stays black.

**Terminal A: kernel log recorder** (start first):
```bash
cd ~/iphone-se-android15 && ./scripts/kmsg.sh
```

**Terminal B: turdus merula** (run inside the folder you extracted it to):
```bash
cd ~/turdus_m3rula && sudo ./bin/turdusra1n -E
```
`-E` stops after PongoOS is running, which is what we want. Users who boot iOS tethered usually add
their pteblock, like this: `sudo ./bin/turdusra1n -T -P block/<your-file>.bin -E`.
That is how this project was developed.

**Terminal C: boot Linux + Android** (after Terminal B finishes):
```bash
cd ~/iphone-se-android15 && ./scripts/boot.sh
```
What you'll see:

1. Kernel text scrolls on the phone.
2. Then a black screen while it connects.
3. Then the Google logo.
4. About 5 minutes later, `BOOTED` appears in Terminal C, and the home screen appears on the phone.

**Terminal D: see and control the phone from the PC:**
```bash
cd ~/iphone-se-android15 && ./scripts/screen.sh
```
A window titled **"iPhone SE"** opens. Click to tap and type to enter text. It reopens by itself
if the phone reboots.

**Back to iOS:** hold **Power + Home** until the screen turns off. The phone then starts normally
(or into recovery mode if your iOS install is tethered, as usual).

### Handy commands (while it's running)

```bash
export ANDROID_SERIAL=172.16.42.1:5555
adb shell                                   # a shell on the phone
adb root && sleep 5 && adb connect 172.16.42.1:5555   # root shell
adb logcat                                  # Android log
grep -a 'ANDROID:\|se1:' ~/se1-work/boot-kmsg.log    # boot messages from our scripts
```

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `turdusra1n` can't find the phone / times out | Use a USB-A port directly on the PC (no hub) and re-enter DFU mode. palera1n's `-p` mode did not work on the development PC; turdus merula did. |
| `boot.sh` waits forever for `enx020000000002` | The kernel didn't start: watch the phone screen. Re-enter DFU and try again. |
| Phone waits for `PC at 172.16.42.2` / no ping | Run `sudo dmesg \| grep -i 'cdc_ncm\|mfi\|timed out'`. `apple_mfi_fastcharge` must not be loaded (`lsmod \| grep mfi` should print nothing; reboot the PC after Step 2). Check NetworkManager isn't managing the link: `nmcli device`. |
| Stuck at `dmctl` / partitions don't connect | `sudo ss -ltnp \| grep 10809` must show nbd-server. If your firewall is on, check `sudo ufw status` lists ports 10809 and 5556. |
| `InitFatalReboot: signal 7` on the phone | The USB link dropped, so Android lost its partitions. Usually suspend: check `adb shell cat /sys/power/wake_lock` shows `se1_nosleep`. |
| Boot loops at the Google logo | Look at the crash log: `adb logcat -b crash`. A `SharedMemory_create … ENOENT` crash means `sys.use_memfd` isn't set (`adb shell getprop sys.use_memfd` must print `true`). |
| Screen backlit but black | Check `adb shell dumpsys SurfaceFlinger \| grep activeMode` shows `640x1136`. If it says `1024x768`, restart the composer: `adb root`, then `adb shell 'kill $(pidof android.hardware.composer.hwc3-service.drm)'`. |
| Phone gets hot / slow | Normal: everything is drawn by the CPU with no power management yet. Let it cool down. Don't let it **charge** while it's very cold (below about 5 °C). |
| `scrcpy` errors about `NoSuchMethodException` | You're using an old packaged scrcpy. Use `scripts/screen.sh`, which uses the up-to-date one from Step 2. |
| Settings shows "emulated device" | The emulator image's model name. `android.sh` replaces the model and brand at boot (new, still being tested). |

### Touchscreen

The SE's touch controller wiring is identical to the iPhone 6s. From the iOS device tree
(`/arm-io/spi2/multi-touch`), it uses:

* bus **spi2**
* reset on **GPIO 75**
* interrupt on **GPIO 142**
* chip select on **GPIO 44**

To experiment, build the kernel with `SE1_TOUCH=1 ./scripts/10-kernel.sh`. That applies the iPhone 6s
SPI/touch patch series by [modpunk](https://github.com/modpunk/Omarchy-iPhone6s), plus
[`patches/kernel/0003`](patches/kernel). Even on the 6s, that work only gets coarse (quadrant) touch
reports so far. Three things are still missing:

* the touch firmware, from your own iOS (`/usr/share/firmware/multitouch/N69.mtprops`)
* the analog power supply
* calibration

[`tools/adt_dump.py`](tools/adt_dump.py) prints hardware details from an iOS `DeviceTree.n69ap.im4p`
(found inside the IPSW). Help is welcome.

> [!TIP]
> **Coming next:** [pull request #1](https://github.com/imusingwinxp-ops/iPhone-SE-Android15/pull/1) moves the kernel and m1n1 to [OrchardLinux](https://github.com/OrchardLinux/linux), which already describes the SE's touchscreen, Wi-Fi, Bluetooth and audio and passes the touch calibration from m1n1. It is **not yet tested on a real phone** - boot reports on that branch are very welcome.


---

## Credits

This project only glues together the hard work of others:

* **[HoolockLinux](https://github.com/HoolockLinux)**: Linux and m1n1 for A7–A11 Apple devices
* **[Asahi Linux](https://asahilinux.org)**: m1n1, Apple drivers, the Z2 touch driver
* **[checkra1n / PongoOS](https://github.com/checkra1n/pongoOS)**, and the **checkm8** exploit by axi0mX
* **[turdus merula](https://sep.lol)**: A9/A10 tethered boot tooling
* **[AOSP](https://source.android.com)**: Android, Cuttlefish, SwiftShader, minigbm, drm_hwcomposer
* **[unix3dgforce/lpunpack](https://github.com/unix3dgforce/lpunpack)**: super image unpacker
* **[modpunk/Omarchy-iPhone6s](https://github.com/modpunk/Omarchy-iPhone6s)**: iPhone 6s SPI and touch research
* **[BusyBox](https://busybox.net)** and **[scrcpy](https://github.com/Genymobile/scrcpy)**

---

## Legal disclaimer

**Please read this before using anything in this repository.**

* **No affiliation.** This is an independent, non-commercial hobby project. It is **not affiliated
  with, endorsed by, or sponsored by Apple Inc., Google LLC, or any other company**.
  Apple, iPhone and iOS are trademarks of Apple Inc. Android, Google, Pixel and the Google logo are
  trademarks of Google LLC. All other trademarks belong to their owners and are used here only to
  describe compatibility.
* **No proprietary files are distributed.** This repository has only original scripts, small
  source-code patches and documentation. It does **not** contain, and you must not add to it:
  * Apple firmware, iOS files or IPSWs
  * Google or Android system images or APEX packages
  * SHSH/SEP "blocks"
  * any other copyrighted binaries

  The scripts download such files only from their official sources, onto your own computer, and you
  are responsible for following the licence terms of each one (for example, the Android SDK licence,
  which you must read and accept yourself).
* **Your own device only.** Use this only on a device you own, or are allowed to modify. Using
  exploits (such as checkm8) on devices you don't own may be illegal where you live.
* **No warranty, use at your own risk.** The software is provided **"as is"**, without warranty of
  any kind. The authors are **not liable** for any damage, data loss, bricked or overheated devices,
  battery damage, voided warranties, or any other consequence of using it. Software-only boot
  methods like this normally leave the phone's storage untouched, but there is no guarantee.
  **Back up your device first.**
* **Not for daily use.** This is not secure (SELinux is permissive, adb is open on the USB network,
  there are no security updates), and it is not suitable for personal data, banking, or emergency calls.
* **Not legal advice.** If you're unsure whether something is allowed where you live, ask a qualified
  professional.

## License

* Original scripts, tools and documentation: **GPL-2.0-only** (see [`LICENSE`](LICENSE)).
* Kernel patches in [`patches/kernel`](patches/kernel) are derivative works of the Linux kernel and
  are likewise licensed under **GPL-2.0-only**.
* Third-party projects that the scripts download keep their own licences.
