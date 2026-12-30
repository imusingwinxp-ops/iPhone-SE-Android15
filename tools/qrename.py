#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""
Prepare the Cuttlefish minigbm gralloc mapper for the Android 15 emulator image.

mapper.minigbm.so needs newer copies of libc++, libbase, libutils, ... than the
ones on the Android 15 image. Loading both would clash, so every library the
mapper needs is copied under a different name of the SAME length
(libX.so -> qibX.so, android.X.so -> qndroid.X.so) and every DT_NEEDED/SONAME
string in the set is rewritten in place. Same-length edits keep the ELF layout
(and its RELR relocations) intact - patchelf corrupts them.

Usage: qrename.py SEARCH_DIR [SEARCH_DIR ...] --out OUTDIR
  Output: OUTDIR/hw/mapper.minigbm.so and OUTDIR/odm/q*.so
"""
import argparse, os, shutil, subprocess, sys

LIBS = [
    "libbase.so", "libc++.so", "libcutils.so", "libdmabufheap.so", "libdrm.so",
    "libgralloctypes.so", "libhidlbase.so", "libminigbm_gralloc.so", "libutils.so",
    "android.hardware.common-V2-ndk.so", "android.hardware.graphics.allocator-V2-ndk.so",
    "android.hardware.graphics.common@1.0.so", "android.hardware.graphics.common@1.1.so",
    "android.hardware.graphics.common@1.2.so", "android.hardware.graphics.common-V7-ndk.so",
    "android.hardware.graphics.mapper@4.0.so",
]


def qname(n):
    return "q" + n[1:]


def find(name, dirs):
    hits = []
    for d in dirs:
        for root, _, files in os.walk(d):
            if name in files and "lib64" in root:
                hits.append(os.path.join(root, name))
    if not hits:
        return None
    # prefer copies that live inside the gralloc APEX payload, then vendor
    hits.sort(key=lambda p: (0 if "gralloc" in p else 1, len(p)))
    return hits[0]


def patch(path):
    data = bytearray(open(path, "rb").read())
    n = 0
    for lib in LIBS + ["mapper.minigbm.so"]:
        if lib == "mapper.minigbm.so":
            continue
        old, new = b"\0" + lib.encode() + b"\0", b"\0" + qname(lib).encode() + b"\0"
        i = data.find(old)
        while i >= 0:
            data[i:i + len(old)] = new
            n += 1
            i = data.find(old, i + len(new))
    open(path, "wb").write(data)
    return n


def needed(path):
    try:
        out = subprocess.run(["readelf", "-d", path], capture_output=True, text=True, check=True).stdout
    except Exception:
        return []
    return [l.split("[")[1].split("]")[0] for l in out.splitlines() if "(NEEDED)" in l or "(SONAME)" in l]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    hw, odm = os.path.join(a.out, "hw"), os.path.join(a.out, "odm")
    os.makedirs(hw, exist_ok=True)
    os.makedirs(odm, exist_ok=True)
    mapper = find("mapper.minigbm.so", a.dirs)
    if not mapper:
        sys.exit("qrename: mapper.minigbm.so not found in " + " ".join(a.dirs))
    print("mapper: " + mapper)
    shutil.copy(mapper, os.path.join(hw, "mapper.minigbm.so"))
    missing = []
    for lib in LIBS:
        src = find(lib, a.dirs)
        if not src:
            missing.append(lib)
            continue
        print("  %-48s <- %s" % (qname(lib), src))
        shutil.copy(src, os.path.join(odm, qname(lib)))
    if missing:
        sys.exit("qrename: not found: " + ", ".join(missing))
    total = 0
    for d in (hw, odm):
        for f in sorted(os.listdir(d)):
            total += patch(os.path.join(d, f))
    print("rewrote %d library name references" % total)
    bad = []
    for d in (hw, odm):
        for f in sorted(os.listdir(d)):
            for dep in needed(os.path.join(d, f)):
                if dep in LIBS:
                    bad.append("%s still references %s" % (f, dep))
    if bad:
        sys.exit("qrename: " + "; ".join(bad))
    print("ok: no file in the set references an original library name")


if __name__ == "__main__":
    main()
