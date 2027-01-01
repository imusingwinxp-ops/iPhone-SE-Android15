# Android 15 on the iPhone SE (1st generation)

> [!WARNING]
> **Your warranty is now void.**
>
> I am not responsible for bricked devices, dead SD cards, thermonuclear war, or you getting fired because the alarm app failed. Please do some research if you have any concerns about features included in this project before trying it! **YOU** are choosing to make these modifications, and if you point the finger at me for messing up your device, I will laugh at you. Hard. A lot.

An experimental, **tethered, RAM-only** port of Android 15 to the original iPhone SE (2016, A9) using Checkm8.
Nothing is installed on the phone: it boots Linux and Android straight into memory over USB,
and the Android system itself is served from your PC. Reboot the phone and it is an iPhone again.

> [!IMPORTANT]
> **This is not an emulator. Android really runs on the iPhone's own hardware.**
>
> You'll see the word "emulator" in this guide, and "About emulated device" in the phone's Settings.
> That's only because of **where the Android files come from**: Google doesn't make Android for iPhones,
> so this project starts from the Android 15 system image that Google publishes for its Android Emulator.
> It's ordinary 64-bit ARM Android, built for the same kind of processor the iPhone has. Some of the
> emulator's labels and leftover parts are still in there.
>
> * **On the iPhone:** the Linux kernel, Android and every app, running directly on its A9 chip, with its
>   own GPU, screen, touchscreen, buttons and battery. There is no virtual machine.
> * **On the PC:** only the files. It starts the phone and then acts as its hard drive over USB. It
>   doesn't run Android or draw the picture.
>
> Check it yourself while it's running: `adb shell cat /proc/device-tree/model` names the iPhone, and
> `adb shell dumpsys SurfaceFlinger | grep GLES` names its PowerVR GPU.

This project is tested on Linux Mint XFCE edition PC's, with kernel version: 7.0.0-44.
Please Note that using a different version of Linux Mint or a different kernel can cause issues when compiling and/or executing, although this is unlikely.

The specs of the development PC are below:

Intel Core N95

16GB LPDDR5

Intel UHD Graphics Xe 16EUs

512GB SATA M.2 SSD


> [!NOTE]
> This project is under active maintenance.

> [!TIP]
> **New: sound, the headphone jack and vibration work.** Everything plays through the iPhone's own speaker,
> moves to headphones when you plug them in ([Step 11](#step-11-optional-turn-on-sound)), and the phone
> vibrates when you type ([Step 12](#step-12-optional-turn-on-vibration)).
>
> **Apps open almost twice as fast**, from 7.5 to 3.9 seconds on average
> ([how it was measured](#how-fast-do-apps-open)). You can also add the **Google Play Store**
> ([Step 10](#step-10-optional-add-the-google-play-store)), and **Settings > Battery** no longer crashes.
> Already set up? See [Updating to the latest version](#updating-to-the-latest-version).

<p align="center">
  <img src="docs/images/speed-demo.gif" width="270" alt="Opening the app drawer and then the Play Store on an iPhone SE running Android 15">
  <img src="docs/images/play-store-updates.jpg" width="249" alt="The Play Store downloading updates for Gboard, Google Drive and Speech Recognition on an iPhone SE"><br>
  <b>In real time, not sped up</b>: the app drawer opens at once, and the Play Store is ready about 2 seconds after the tap. Right: updating apps over Wi-Fi.<br>
  ▶ <a href="docs/video/speed-demo.mp4"><b>Full quality video</b></a> (7 seconds, no sound)
</p>

<p align="center">
  <img src="docs/images/wifi-browsing.jpg" width="270" alt="Chrome on an iPhone SE running Android 15, showing a Google search over Wi-Fi">
  <img src="docs/images/wifi-networks.jpg" width="270" alt="Android's Internet settings on an iPhone SE, connected to Wi-Fi (network names blurred)"><br>
  <b>Online over the iPhone SE's own Wi-Fi chip</b>: browsing in Chrome, and connected in Settings (network names blurred).
</p>

<p align="center">
  ▶ <a href="docs/video/wifi-youtube.mp4"><b>YouTube over Wi-Fi</b></a> (30 seconds, no sound: playing a video in Chrome, full screen and back. Video shown: "iPhone 6S... on iOS 6" by 91Tech)
</p>

<p align="center">
  <img src="docs/images/home-screen.jpg" width="260" alt="Android 15 home screen on an iPhone SE">
  <img src="docs/images/volume-buttons.jpg" width="260" alt="Volume buttons working">
  <img src="docs/images/about-android-15.jpg" width="300" alt="Settings showing Android version 15">
</p>

<p align="center">
  <img src="docs/images/gpu-demo.gif" width="270" alt="Opening the app drawer and quick settings on an iPhone SE, drawn by its own GPU"><br>
  <b>Running on the iPhone SE's own GPU</b>: app drawer, quick settings and home screen.
</p>

<p align="center">
  ▶ <a href="docs/video/gpu-demo.mp4"><b>GPU demo at 60 fps</b></a> (48 seconds: apps, Settings, quick settings, the Android 15 Easter egg)<br>
  ▶ <a href="docs/video/boot-to-android.mp4"><b>From boot to Android</b></a> (3 minutes: kernel log, Google logo, home screen, Settings; one short part is cut out)
</p>

> ⚠️ **Read the [disclaimer](#legal-disclaimer) first.** This is a hobby research project, not a
> product. It is slow, and you use it entirely at your own risk.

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
| Android 15 (16 KB pages) to home screen | ✅ | about 30 Seconds per boot |
| Display | ✅ | 640×1136, on the boot framebuffer |
| **Wi-Fi** | ✅ | Broadcom BCM43452. Finds networks on 2.4 and 5 GHz; tested online on 5 GHz with the Samsung version |
| **GPU acceleration** | ✅ | PowerVR GT7600 through OrchardLinux's Mesa: OpenGL ES 3.1 (ANGLE) on Vulkan 1.2 |
| **Memory compression (zram)** | ✅ | 2 GB of compressed swap for the phone's 2 GB of RAM |
| **Google Play Store** (optional) | ✅ | **new:** installs and updates apps. Google doesn't certify this phone, so some apps (YouTube's update, for example) say they aren't compatible |
| **Overheating protection** | ✅ | the GPU and CPU slow down when hot |
| Touchscreen | ✅ | OrchardLinux Z2 driver + firmware from Apple's iOS restore image |
| Buttons (power, home, volume, mute switch) | ✅ | Working |
| Battery level & charging | ✅ | **new:** a steady percentage (Step 13). Charges from the PC at up to 500 mA: enough at rest with the screen on, but not for videos or games, so start with a well-charged battery |
| **Screen timeout & backlight** | ✅ | **new:** the screen turns off by itself after a minute, and the backlight goes off with it (Step 13) |
| **Shutting down** | ✅ | **new:** the phone really switches off (Step 13). With the cable in, it goes dark and switches off when you unplug it |
| Sleep (deep standby) | ❌ | switched off on purpose: Android's files come over USB, and sleeping would cut that link |
| Temperature sensors | ✅ | CPU and battery temperatures readable |
| adb over USB networking | ✅ | `172.16.42.1:5555` |
| Mirror / control from the PC (optional) - touch is working| ✅ | via [scrcpy](https://github.com/Genymobile/scrcpy): handy for screenshots or typing with a keyboard |
| Bluetooth | 🟡 | the kernel brings the chip up (`hci0`); Android still uses the emulator's virtual Bluetooth |
| **Sound: speaker** | ✅ | **new:** stereo is blended into the one speaker, at 48 kHz. Linux has no speaker protection like Apple's, so the driver limits the volume |
| **Sound: headphone jack** | ✅ | **new:** stereo. Sound moves over by itself when you plug in or unplug, with a pause of a second or two |
| **Vibration** | ✅ | **new:** typing, long presses and notifications. A little weak: the SE has a small spinning motor, not a Taptic Engine |
| Sound: earpiece, microphones, headset button | ❌ | the kernel has drivers; not connected to Android yet |
| Cameras, cellular, sensors (motion, light) | ❌ | not started |
| Storage on the phone | — | not used; Android's partitions and `/data` live on your PC |

> [!NOTE]
> **Fixed:** Android could slow to a crawl, freeze and go back to the Google logo. Its memory service got
> stuck in a loop after closing its first app (kernel patch 0006 has the details).
>
> The phone is still busy and slower for the first 2-3 minutes after a boot, and 2 GB of RAM is tight for
> Android 15. Give it time to settle, and tap **Wait** if you see "System UI isn't responding".

### How fast is it?

Time to draw one frame, measured on the phone with `dumpsys gfxinfo` during about 20 seconds of normal
use. 60 fps needs 16.7 ms or less.

| | Home screen | System UI (quick settings, status bar) |
|---|---|---|
| **Typical frame** (50th percentile) | **12 ms** | **14 ms** |
| 90th percentile | 29 ms | 53 ms |
| 99th percentile | 44 ms | 97 ms |
| Janky frames | 8.7% of 508 | 7.2% of 348 |
| GPU time per frame (50th / 99th percentile) | 3 ms / 12 ms | 3 ms / 10 ms |

The GPU has plenty of headroom. The stutters that remain come mostly from elsewhere: two CPU cores,
2 GB of RAM, and an Android system that is read from the PC over USB.

How System UI got there (typical / 99th percentile frame):

| Setup | Typical | 99th percentile | Janky |
|---|---|---|---|
| GPU, first run | 77 ms | 4950 ms | 88% |
| GPU + zram | 57 ms | 350 ms | 48% |
| **GPU + zram, loaded at boot** | **14 ms** | **97 ms** | **7%** |

<sub>The first two rows were measured on a TSMC iPhone SE soon after restarting its display, the last one on a
Samsung iPhone SE after a clean boot, so this shows progress rather than a strict comparison.</sub>

### How fast do apps open?

Average time to open an app, and how much had to be read from the PC over USB during the test. All rows
come from the same Samsung iPhone SE on the same day, each change added to the ones above it. The last row
is from a second run after the phone had cooled down, where 128 KB took 4.3 s.

| Setup | Average app start | Read over USB |
|---|---|---|
| Before | 7.5 s | 4.2 GB |
| zswap and huge pages off | 7.0 s | 3.9 GB |
| + 2 GB zram, used early (swappiness 180) | 5.5 s | 2.7 GB |
| + 128 KB read-ahead | 4.1 s | 1.7 GB |
| **+ 64 KB read-ahead** (used now) | **3.9 s** | **1.6 GB** |

Android kept throwing files out of memory and fetching them again over USB. Compressing idle apps and
fetching less at a time leaves room to keep those files. An app that is still in memory opens much faster
than this.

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
 pongoterm   ── sends m1n1-android.bin ────────────▶  m1n1 → Linux kernel (OrchardLinux + patches)
                                                        └─ initramfs (BusyBox)
                                                             ├─ USB gadget: network (NCM) + serial
 nbd-server  ◀── Android partitions over USB network ──┤    ├─ nbd-client → device-mapper → /newroot
  (system, system_ext, product, vendor,               │    └─ adds graphics APEXes, switch_root
   system_dlkm, userdata)                              │
 adb / scrcpy ◀───────────── adb over TCP ─────────────└─ Android 15 init → home screen
```

* **Kernel:** [OrchardLinux](https://github.com/OrchardLinux/linux) (Linux for A7–A11 devices, with
  iPhone SE device trees for touch, battery, charging, Wi-Fi, Bluetooth and audio) with 16 KB pages,
  Rust Binder and Android options, plus five patches in [`patches/kernel`](patches/kernel): showing
  Android's buffers on the screen the bootloader set up, showing what the GPU drew instead of an old
  copy in the CPU cache, stopping other programs from taking over the display, resetting the Wi-Fi chip
  safely, and keeping Android's memory service from getting stuck. (OrchardLinux already
  emulates the CRC32 instructions the A9 lacks and Android 15 uses.)
* **Bootloader:** OrchardLinux's [m1n1](https://github.com/OrchardLinux/m1n1), which also passes the
  phone's own touch calibration to Linux.
* **Firmware** for touch, Wi-Fi and Bluetooth is pulled from Apple's official iOS 15.8.8 restore image
  by the [OrchardLinux command line](https://github.com/OrchardLinux/tools) on your PC (about 63 MB
  downloaded) and packed into the initramfs.
* **Android:** Google's official *Android 15 emulator* system image (the 16 KB-page arm64 variant),
  downloaded by you from Google and split into partitions.
* **GPU:** OrchardLinux's [Mesa](https://github.com/OrchardLinux/mesa) has a Vulkan driver for the A9's
  PowerVR GPU, written for desktop Linux. [`patches/mesa`](patches/mesa) teaches it to draw into
  Android's buffers. Android's own ANGLE turns apps' OpenGL ES into Vulkan on top of it.
* **Rest of the graphics:** software Vulkan (SwiftShader, now only a fallback), the minigbm buffer allocator and drm_hwcomposer,
  taken from an official AOSP *Cuttlefish* build and adapted to Android 15 by
  [`tools/patch_apex.py`](tools/patch_apex.py) and [`tools/qrename.py`](tools/qrename.py).
* **No Apple or Google files are included in this repository.** Every one is downloaded by you,
  from the official source, during setup.

## What you need

* An **iPhone SE (1st generation)**, model **iPhone8,4**, with either chip version. **Both have
  been tested.** Check which one you have before you start: see [Which chip?](#which-chip-do-i-have)
* A **USB-A to Lightning cable**. Some USB-C adapters and hubs break checkm8.
* A PC with **Linux Mint 22.x** (64-bit, Intel/AMD). Other Ubuntu 24.04-based systems should work.
  * **50 GB free disk space**: about 20 GB stays in use, the rest is temporary.
  * 8 GB RAM or more.
  * An internet connection for the downloads.
* **turdus merula** (free, from [sep.lol](https://sep.lol)), the tool that puts the phone into PongoOS.
* Time: the first build takes **2–4 hours**, mostly compiling the kernel. After that, booting takes about 10 minutes.

### Which chip do I have?

Apple made the iPhone SE with two versions of the A9 chip. Put the phone in
[DFU mode](#booting-the-phone) and run:

```bash
sudo lsusb -v -d 05ac:1227 2>/dev/null | grep -o 'CPID:[0-9]*'
```

* **`CPID:8003`: TSMC.** Nothing to change.
* **`CPID:8000`: Samsung.** Run this once. New terminals then use the right files by themselves:
  ```bash
  echo 'export SE1_BOARD=n69u' >> ~/.bashrc && export SE1_BOARD=n69u
  ```

To move an existing setup to the other kind of phone, set `SE1_BOARD` (`n69` or `n69u`) and run
Step 3b and Step 8 again. Android and its data stay on your PC, so they move over with you.
Never run two phones at once: they would write to the same `/data`.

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

It also installs Rust (needed for the kernel's Binder driver) and scrcpy (optional, for mirroring the phone on the PC).

```bash
cd ~/iphone-se-android15 && ./scripts/00-host-setup.sh
```

### Step 3: Build the kernel (the long one)

```bash
cd ~/iphone-se-android15 && ./scripts/10-kernel.sh
```

If it stops halfway (power cut, laptop lid), run it again and it carries on where it stopped.

### Step 3b: Get the peripheral firmware (touch, Wi-Fi, Bluetooth)

Installs the OrchardLinux command line into `~/.local/bin` if it's missing (third-party software from
the same project as the kernel), then pulls just the firmware files needed for the SE out of Apple's
iOS 15.8.8 restore image and checks every SHA-256. Nothing is stored in this repository.

```bash
cd ~/iphone-se-android15 && ./scripts/15-firmware.sh
```

Without this step everything still boots, but **touch won't work**.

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

### Step 7b: Build the GPU driver

Builds the PowerVR driver with Google's Android NDK (about 700 MB to download, a few GB on disk).

```bash
cd ~/iphone-se-android15 && ./scripts/55-gpu.sh
```

You can skip this step, but if you do, Android is then drawn by the CPU, which is much slower.

> This script is new. The driver it builds is tested on both phones, but the script itself hasn't been run
> on a freshly installed PC yet. If it stops, please open an issue with its last lines.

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

### Step 10 (optional): Add the Google Play Store

Do this after your first successful boot, **while Android is running**. The script downloads the version
of Google's Android 15 image that includes the Play Store, asks you to accept Google's licence, takes
the store app out of it on your PC and copies it to the phone's `/data`. It needs about 9 GB of free space
for a while. Nothing from Google is included in this repository.

```bash
cd ~/iphone-se-android15 && ./scripts/70-playstore.sh
```

Then shut Android down and boot it again. To check it: `./scripts/70-playstore.sh --check`.
To switch it off: `./scripts/70-playstore.sh --off`.

Use a spare Google account, because this system
isn't secure (see the [disclaimer](#legal-disclaimer)).

> This is a tidied-up version of the script that installed the Play Store on the test phone. This exact
> version hasn't been run on a phone yet. If it stops, please open an issue with its last lines.

### Step 11 (optional): Turn on sound

Also done **while Android is running**. It builds the missing drivers for the speaker and the headphone
jack into one module for the kernel you're already using, which takes about a minute, and starts it. After
that, sound comes on by itself at every boot. You need the latest version of this project on the phone
first: see [Updating to the latest version](#updating-to-the-latest-version).

```bash
cd ~/iphone-se-android15 && ./scripts/75-sound.sh
```

If a video app was already open, close it completely and open it again.

* **Check it** while something is playing: `./scripts/75-sound.sh --check`
* **Headphones too quiet or too loud?** `./scripts/75-sound.sh --volume 25`. A lower number is louder: 50 is
  silent and 0 is the loudest. It starts at 30. Go down in small steps, and take them out of your ears first.
* **Remove it:** `./scripts/75-sound.sh --off`

### Step 12 (optional): Turn on vibration

Same idea, **while Android is running**. It installs a driver for the motor, and a small helper that connects
it to Android. (Google's emulator image has a vibrator service that only pretends to vibrate.)

```bash
cd ~/iphone-se-android15 && ./scripts/80-vibration.sh
```

Then **shut Android down and boot it again**: Android only looks for a vibrator when it starts. To test it:
`./scripts/80-vibration.sh --check`. To remove it: `./scripts/80-vibration.sh --off`.

### Step 13 (optional): Steady battery, screen off, and real shutdown

Same idea, **while Android is running**. It installs three small things that make the phone nicer to use
every day:

* **Battery percentage.** The battery chip keeps changing its mind about how much the battery can hold,
  depending on how busy the phone is, so the percentage jumped around: 79% to 68% in about a minute. A small
  program works it out from the charge used since the battery was last full, which doesn't jump.
* **Backlight.** Without this, the screen goes black but stays lit.
* **Shutting down.** Nothing in the kernel could tell the phone's power chip to switch off, so the phone hung
  with text on the screen.

```bash
cd ~/iphone-se-android15 && git pull && ./scripts/85-power.sh
```

Then **shut Android down and boot it again**. That shutdown still hangs like before: wait about 10 seconds after
the last line of text, then hold **Power + Home** until the screen goes black.

* **Check it** after the restart: `./scripts/85-power.sh --check`
* **Remove it:** `./scripts/85-power.sh --off`

From then on, shut down from Android's power menu. **Unplugged**, the phone switches off. **Plugged in**, the
screen goes dark and the phone waits, and it switches off when you pull the cable. Plugging it in again turns it
on, as with any iPhone.

> Sound, the headphone jack and vibration were tested on a **Samsung** iPhone SE, where they start by
> themselves after a restart. The TSMC version uses the same parts but hasn't been tested. These two install
> scripts build exactly what was tested, but the scripts themselves haven't been run on a phone yet.
>
> The same goes for Step 13: its parts were tested on a **Samsung** iPhone SE, including a restart and two
> shutdowns, but not on the TSMC version, and this install script itself hasn't been run on a phone yet.

---

## Booting the phone

You need **three terminal windows** (a fourth is optional). Do it in this order every time.

**Put the phone in DFU mode:** connect it to the PC. Hold **Power + Home** for 8 seconds, then let go
of **Power** but keep holding **Home** for another 8 seconds. The screen stays black.

**Terminal A: kernel log recorder** (start first):
```bash
cd ~/iphone-se-android15 && ./scripts/kmsg.sh
```

**Terminal B: turdus merula** (run inside the folder you extracted it to):
```bash
cd ~/turdus_m3rula && sudo ./bin/turdusra1n -T -P block/<your-file>.bin -E
```
Replace `<your-file>` with your pteblock file; turdus merula's own guide shows how to make one.
`-E` stops as soon as PongoOS is running, which is all we need. It has to be combined with a mode such
as `-T`: on its own, the tool only prints its help.

**Terminal C: boot Linux + Android** (after Terminal B finishes):
```bash
cd ~/iphone-se-android15 && ./scripts/boot.sh
```
What you'll see:

1. Kernel text scrolls on the phone.
2. Then a black screen while it connects.
3. Then the Google logo.
4. After a minute or two (longer the first time), `BOOTED` appears in Terminal C, and the home screen appears on the phone.

The `GLES:` line should say **PowerVR**. If it says SwiftShader, the CPU is still doing the drawing.

Now use the phone with its **touchscreen** and buttons, like any phone.

**Terminal D (optional): mirror the phone on the PC:**
```bash
cd ~/iphone-se-android15 && ./scripts/screen.sh
```
A window titled **"iPhone SE"** opens, mirroring the phone. You can click and type in it too, which
helps for typing long text, taking screenshots or demoing on a big screen. It reopens by itself if
the phone reboots. You don't need it to use the phone.

**Back to iOS:** hold **Power + Home** until the screen turns off. The phone then starts normally
(or into recovery mode if your iOS install is tethered, as usual).

### Updating to the latest version

If you set this up before, you don't have to start again. Your Android data is kept.

```bash
cd ~/iphone-se-android15 && git pull
./scripts/10-kernel.sh && ./scripts/30-busybox.sh && ./scripts/55-gpu.sh && ./scripts/60-initramfs.sh
```

**Is Wi-Fi already working for you?** Then the kernel and drivers haven't changed since, and this is enough
for the speed-up and the Battery fix:

```bash
cd ~/iphone-se-android15 && cp ~/se1-work/boot/m1n1-android.bin ~/se1-work/boot/m1n1-android-old.bin
git pull && ./scripts/60-initramfs.sh
```

The first command keeps your old boot file. To go back to it:
`cp ~/se1-work/boot/m1n1-android-old.bin ~/se1-work/boot/m1n1-android.bin`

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
| The phone restarts at the end of the bootloader text, before the Google logo | **Just try again:** go back into DFU mode and boot the same file. This happens at random, and the cause isn't known yet. The same boot file can crash once and start normally the next time, so one crash doesn't mean your build is bad. |
| `SEND_PONGO_FAILED` in Terminal B | checkm8 missed. Go back into DFU mode and run the command again. |
| `Segmentation fault` in Terminal B | turdusra1n itself crashed on the PC. Every try needs a **fresh** DFU mode: unplug the phone, hold **Power + Home** for about 15 seconds, plug it in again, enter DFU mode and run the command once. |
| The battery shows 0% | Keep the phone **plugged in** (at 0% on battery, Android switches off) and restart it. If it stays at 0%, run `./scripts/85-power.sh --off`, restart, and please open an issue. |
| Shutting down still hangs | It can take up to 30 seconds, and the phone stays dark until you unplug it. Run `./scripts/85-power.sh --check`: if it says `not loaded`, install Step 13 again and restart. |
| No sound | Close the video app completely and open it again. Then run `./scripts/75-sound.sh --check`. If it says `skipped`, the phone restarted while the driver was loading: after `adb root`, run `adb shell rm /data/se1/sound/trying*` and restart. |
| No vibration | Restart the phone once after Step 12. Then run `./scripts/80-vibration.sh --check`: it should give one long buzz and say `helper inside the vibrator service` with a number above 0. |
| Play Store says "Device is not certified" | Expected on custom Android. Run `./scripts/70-playstore.sh --id` and register the number at [google.com/android/uncertified](https://www.google.com/android/uncertified). Keep the number private. |
| An app "isn't compatible with your device" | The Play Store decides this. The phone isn't certified and has no camera or sensors in Android yet, and some apps require those. For YouTube, use `m.youtube.com` in Chrome. |
| `boot.sh` waits forever for `enx020000000002` | The kernel didn't start: watch the phone screen. Re-enter DFU and try again. |
| Phone waits for `PC at 172.16.42.2` / no ping | Run `sudo dmesg \| grep -i 'cdc_ncm\|mfi\|timed out'`. `apple_mfi_fastcharge` must not be loaded (`lsmod \| grep mfi` should print nothing; reboot the PC after Step 2). Check NetworkManager isn't managing the link: `nmcli device`. |
| Stuck at `dmctl` / partitions don't connect | `sudo ss -ltnp \| grep 10809` must show nbd-server. If your firewall is on, check `sudo ufw status` lists ports 10809 and 5556. |
| `InitFatalReboot: signal 7` on the phone | The USB link dropped, so Android lost its partitions. Usually suspend: check `adb shell cat /sys/power/wake_lock` shows `se1_nosleep`. |
| Boot loops at the Google logo | Look at the crash log: `adb logcat -b crash`. A `SharedMemory_create … ENOENT` crash means `sys.use_memfd` isn't set (`adb shell getprop sys.use_memfd` must print `true`). |
| Screen backlit but black | Check `adb shell dumpsys SurfaceFlinger \| grep activeMode` shows `640x1136`. If it says `1024x768`, restart the composer: `adb root`, then `adb shell 'kill $(pidof android.hardware.composer.hwc3-service.drm)'`. |
| Phone gets hot / slow | About 45-55 °C is normal; the GPU slows down from 60 °C. If the boot log says `GPU is not a cooling device`, **stop**: that kernel has no overheating protection. Re-run Step 3 and Step 8. Don't let it **charge** while it's very cold (below about 5 °C). |
| `GLES:` says SwiftShader | The GPU driver isn't loaded. Run `adb root`, then `adb shell ls -l /data/se1/`. If `vulkan.powervr.so.off` is there, the display kept crashing and the phone went back to the CPU by itself; rename it back to try again. If there is no driver at all, run Step 7b and Step 8. |
| Black screen after `adb shell stop` and `start` | Fixed by kernel patch 0004. Re-run Step 3 and Step 8. |
| Stuck on `Could not find ... IAllocator/default`, or many `X`s in `boot.sh` | The USB network died while Android was starting. `se1-keepnet.sh` and `boot.sh` are there to prevent this, so make sure you have the latest version, re-run Step 8 and boot again. |
| `turdusra1n` prints its help and `OPTION_NOT_FOUND` | `-E` needs a mode next to it: `-T -P block/<your-file>.bin -E`. |
| `scrcpy` errors about `NoSuchMethodException` | You're using an old packaged scrcpy. Use `scripts/screen.sh`, which uses the up-to-date one from Step 2. |
| Settings says "About emulated device" | Expected, and only a leftover label from Google's image (see the note at the top). The model below it should say **iPhone SE**: if it says `sdk_gphone`, the boot log should show `se1: identity patched`, so run Step 8 again. |
| Touch doesn't respond | See [Touchscreen](#touchscreen). `grep -a apple-z2 ~/se1-work/boot-kmsg.log` shows how far the driver got. `Direct firmware load ... failed` means Step 3b was skipped. |
| Stuck at "Pixel is starting", phone hot, load > 20 | Something is busy-looping. Check `adb shell top -b -n1 -m 8`. The emulator's `libgoldfish-rild` (mobile radio) and `goldfish-logcat` are switched off by `android.sh`; tell us if another one shows up. |
| m1n1 build: `undefined reference to __aarch64_ldclr8_acq` | Fixed in `scripts/20-bootchain.sh` (adds `-mno-outline-atomics`). Delete `~/se1-work/boot/m1n1-src` and re-run Step 4 if you built it before this fix. |
| m1n1 on the phone says `Devicetree found but no kernel` | The kernel build didn't finish, so `Image.gz` was missing when Step 8 ran. Re-run Step 3, then Step 8. |

### GPU

* Android's OpenGL layer (ANGLE) wants a few things the driver can't do yet: framebuffer fetch,
  advanced blending and implicit multisample resolve. `initramfs/se1-net.rc` switches those off.
* The driver must be linked for **16 KB pages**, or Android crashes while loading it.
  `scripts/55-gpu.sh` checks this.
* Odd shapes or missing effects? Please open an issue and attach `adb logcat -d | grep MESA`: the
  driver names every operation it refuses.

### Wi-Fi

* **Keep the USB cable connected.** Android's storage is on your PC, so unplugging it freezes the phone,
  even when the phone is online over Wi-Fi.
* The chip must get its firmware on the **first** try at boot. If it doesn't, it crashes about once a
  second until the next restart. Check with `adb shell 'dmesg | grep -c "halted or crashed"'`: it should
  print `0`. If it doesn't, run Step 3, Step 3b and Step 8 again.
* adb gives **root access without asking**, so `netfix.sh` blocks it on Wi-Fi and leaves it open over USB
  only. Still, only join networks you trust.

### Touchscreen

Touch comes from OrchardLinux's `apple-z2` driver. Four things all have to be in place, and each one
silently breaks touch if it's missing:

1. **The firmware** `apple/n69-fwstart.z2fw` from Step 3b, inside the initramfs, so the driver finds
   it during early boot. The boot log should show `apple-z2 spi2.0: family 87`, `sensor 25x10`, and
   `input: iPhone8,4 Touchscreen`.
2. **The power supplies**: the Chestnut and Antigua PMIC touch rails. These need
   `CONFIG_REGULATOR` + `CONFIG_REGULATOR_APPLE_PMIC_TOUCH`. Without `CONFIG_REGULATOR`, the
   kernel pretends the power is on and the controller never answers.
3. **The 32 kHz touch clock**: `CONFIG_COMMON_CLK_APPLE_T8010_TOUCH`.
4. **The calibration**, which OrchardLinux's m1n1 copies from the phone at every boot.

`scripts/10-kernel.sh` sets all the kernel options and checks them.
To test: `adb shell getevent -lp` must list **"iPhone8,4 Touchscreen"**.

[`tools/adt_dump.py`](tools/adt_dump.py) prints hardware details from an iOS `DeviceTree.n69ap.im4p`
(found inside the IPSW), which is handy for future hardware work.

---

## Credits

Without the hard work of others, this project would not have been possible:

* **[OrchardLinux](https://github.com/OrchardLinux)**: the kernel, m1n1, firmware tooling and PowerVR Mesa driver that make touch, battery, charging and the GPU work
* **[Mesa](https://mesa3d.org)**, Imagination Technologies and Google: the Vulkan driver, and the Android code that the GPU patch is based on
* **The OrchardLinux contributors** behind the A9 sound port driver (Berkay Kösebay), the headphone chip driver
  (ricktav) and the vibration motor's settings (sevi361), which sound and vibration here are built on, and the
  power-off driver for other Apple power chips, which ours follows
* **[x-eon-max](https://github.com/x-eon-max)**: [pull request #1](https://github.com/imusingwinxp-ops/iPhone-SE-Android15/pull/1), moving the project to OrchardLinux
* **[HoolockLinux](https://github.com/HoolockLinux)**: Linux and m1n1 for A7–A11 Apple devices (the first working version of this port)
* **[Asahi Linux](https://asahilinux.org)**: m1n1, Apple drivers, the Z2 touch driver
* **[checkra1n / PongoOS](https://github.com/checkra1n/pongoOS)**, and the **checkm8** exploit by axi0mX
* **[turdus merula](https://sep.lol)**: A9/A10 tethered boot tooling
* **[AOSP](https://source.android.com)**: Android, Cuttlefish, SwiftShader, minigbm, drm_hwcomposer
* **[unix3dgforce/lpunpack](https://github.com/unix3dgforce/lpunpack)**: super image unpacker
* **[modpunk/Omarchy-iPhone6s](https://github.com/modpunk/Omarchy-iPhone6s)**: early iPhone 6s SPI and touch research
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
* **Be careful using.** This is not secure (SELinux is permissive, adb is open on the USB network,
  there are no security updates), and it is not suitable for personal data, banking, or emergency calls.
* **Not legal advice.** If you're unsure whether something is allowed where you live, ask a qualified
  professional.

## License

* Original scripts, tools and documentation: **GPL-2.0-only** (see [`LICENSE`](LICENSE)).
* Kernel patches in [`patches/kernel`](patches/kernel) are derivative works of the Linux kernel and
  are likewise licensed under **GPL-2.0-only**.
* Mesa patches in [`patches/mesa`](patches/mesa) are under Mesa's own **MIT** licence.
* Third-party projects that the scripts download keep their own licences.
