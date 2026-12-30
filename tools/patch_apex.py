#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""
Make Cuttlefish (Android 16+) vendor APEXes load on the Android 15 emulator image.

What it changes (all edits are same-length, in place inside the APEX payload):
  * VINTF fragments:  manifest version="9.0"  ->  "8.0"   (Android 15 only knows 8.0)
  * AndroidManifest.xml (binary XML): minSdkVersion > 35  ->  35
  * --drmhwc only: the drm_hwcomposer service calls
      AIBinder_Class_setTransactionCodeToFunctionNameMap@LIBBINDER_NDK36
    which Android 15's libbinder_ndk does not have. The call is only a debugging
    aid, so the import is redirected to AIBinder_Class_getDescriptor and the
    version requirement lowered to LIBBINDER_NDK31 (vna_hash updated to match).

The zip is then rewritten with correct CRCs and sizes. Stored entries keep their
original alignment (apex_payload.img must stay 4096-aligned). The APK signing
block is copied unchanged - it no longer matches, which the Android 15 emulator
image (userdebug, permissive) tolerates for pre-installed vendor APEXes.

Usage: patch_apex.py IN.apex OUT.apex [--drmhwc] [--min-sdk 35]
"""
import argparse, struct, sys, zlib

MIN_SDK_ATTR = 0x0101020C  # android:minSdkVersion


def die(msg):
    sys.exit("patch_apex: ERROR: " + msg)


# ---------------------------------------------------------------- binary XML
def patch_axml_min_sdk(data, target):
    b = bytearray(data)
    if struct.unpack_from("<HH", b, 0)[0] != 0x0003:
        die("AndroidManifest.xml is not binary XML")
    resmap, off, changed = [], 8, 0
    while off + 8 <= len(b):
        ctype, hsize, csize = struct.unpack_from("<HHI", b, off)
        if csize < 8:
            die("bad AXML chunk")
        if ctype == 0x0180:  # resource map
            n = (csize - hsize) // 4
            resmap = list(struct.unpack_from("<%dI" % n, b, off + hsize))
        elif ctype == 0x0102:  # start element
            ext = off + hsize
            astart, asize, acount = struct.unpack_from("<HHH", b, ext + 8)
            for i in range(acount):
                a = ext + astart + i * asize
                name = struct.unpack_from("<I", b, a + 4)[0]
                if name < len(resmap) and resmap[name] == MIN_SDK_ATTR:
                    dtype = b[a + 15]
                    val = struct.unpack_from("<I", b, a + 16)[0]
                    if dtype in (0x10, 0x11):
                        if val > target:
                            struct.pack_into("<I", b, a + 16, target)
                            changed += 1
                            print("  minSdkVersion %d -> %d" % (val, target))
                        else:
                            print("  minSdkVersion already %d" % val)
                    else:
                        die("minSdkVersion is not an integer (type 0x%x)" % dtype)
        off += csize
    return bytes(b), changed


# ---------------------------------------------------------------- byte patches
def elf_hash(name):
    h = 0
    for c in name:
        h = ((h << 4) + c) & 0xFFFFFFFF
        g = h & 0xF0000000
        if g:
            h ^= g >> 24
        h &= ~g & 0xFFFFFFFF
    return h


def replace_all(buf, old, new, label):
    assert len(old) == len(new)
    n, i = 0, buf.find(old)
    while i >= 0:
        buf[i:i + len(old)] = new
        n += 1
        i = buf.find(old, i + len(new))
    print("  %-46s %d replaced" % (label, n))
    return n


def patch_payload(data, drmhwc):
    buf = bytearray(data)
    replace_all(buf, b'manifest version="9.0"', b'manifest version="8.0"', "VINTF manifest 9.0 -> 8.0")
    if drmhwc:
        old = b"\0AIBinder_Class_setTransactionCodeToFunctionNameMap\0"
        rep = b"\0AIBinder_Class_getDescriptor\0"
        new = rep + b"\0" * (len(old) - len(rep))
        if replace_all(buf, old, new, "binder import -> AIBinder_Class_getDescriptor") == 0:
            die("drm_hwcomposer symbol not found (payload compressed, or a different build?)")
        v_old, v_new = b"\0LIBBINDER_NDK36\0", b"\0LIBBINDER_NDK31\0"
        h_old = struct.pack("<I", elf_hash(v_old.strip(b"\0")))
        h_new = struct.pack("<I", elf_hash(v_new.strip(b"\0")))
        spots, i = [], buf.find(v_old)
        while i >= 0:
            spots.append(i)
            i = buf.find(v_old, i + 1)
        if not spots:
            die("LIBBINDER_NDK36 not found")
        hashes = 0
        for s in spots:
            buf[s:s + len(v_old)] = v_new
            lo, hi = max(0, s - (1 << 20)), min(len(buf), s + (1 << 20))
            j = buf.find(h_old, lo, hi)
            while j >= 0:
                buf[j:j + 4] = h_new
                hashes += 1
                j = buf.find(h_old, j + 4, hi)
        print("  %-46s %d strings, %d hashes" % ("version LIBBINDER_NDK36 -> NDK31", len(spots), hashes))
        if hashes < len(spots):
            die("did not find a vna_hash for every LIBBINDER_NDK36 reference")
    return bytes(buf)


# ---------------------------------------------------------------- zip rewrite
def read_zip(raw):
    eocd = raw.rfind(b"PK\x05\x06")
    if eocd < 0:
        die("not a zip file")
    total, cd_size, cd_off = struct.unpack_from("<HII", raw, eocd + 10)
    entries, p = [], cd_off
    for _ in range(total):
        if raw[p:p + 4] != b"PK\x01\x02":
            die("bad central directory")
        f = struct.unpack_from("<4s6H3I5H2I", raw, p)
        (_, vmade, vneed, flags, method, mtime, mdate, crc, csize, usize,
         nlen, xlen, clen, disk, iattr, eattr, loff) = f
        name = raw[p + 46:p + 46 + nlen]
        cextra = raw[p + 46 + nlen:p + 46 + nlen + xlen]
        comment = raw[p + 46 + nlen + xlen:p + 46 + nlen + xlen + clen]
        p += 46 + nlen + xlen + clen
        if raw[loff:loff + 4] != b"PK\x03\x04":
            die("bad local header for %r" % name)
        lnlen, lxlen = struct.unpack_from("<HH", raw, loff + 26)
        lextra = raw[loff + 30 + lnlen:loff + 30 + lnlen + lxlen]
        doff = loff + 30 + lnlen + lxlen
        entries.append(dict(name=name, vmade=vmade, vneed=vneed, flags=flags & ~0x8, method=method,
                            mtime=mtime, mdate=mdate, csize=csize, usize=usize, cextra=cextra,
                            comment=comment, iattr=iattr, eattr=eattr, lextra=lextra, loff=loff,
                            doff=doff, data=raw[doff:doff + csize]))
    entries.sort(key=lambda e: e["loff"])
    end_data = max(e["doff"] + e["csize"] for e in entries)
    sigblock = b""
    if raw[cd_off - 16:cd_off] == b"APK Sig Block 42":
        size = struct.unpack_from("<Q", raw, cd_off - 24)[0]
        sigblock = raw[cd_off - size - 8:cd_off]
    return entries, sigblock


def write_zip(entries, sigblock):
    out = bytearray()
    for e in entries:
        name, data = e["name"], e["data"]
        if e["method"] == 0:
            align = 4096 if e["doff"] % 4096 == 0 else (4 if e["doff"] % 4 == 0 else 1)
            base = len(out) + 30 + len(name)
            pad = (-(base + 6)) % align
            extra = struct.pack("<HHH", 0xD935, 2 + pad, align) + b"\0" * pad
        else:
            extra = e["lextra"]
        e["new_off"] = len(out)
        out += struct.pack("<4s5H3I2H", b"PK\x03\x04", e["vneed"], e["flags"], e["method"], e["mtime"],
                           e["mdate"], e["crc"], len(data), e["usize"], len(name), len(extra))
        out += name + extra + data
        e["csize"] = len(data)
    out += sigblock
    cd_off = len(out)
    for e in entries:
        out += struct.pack("<4s6H3I5H2I", b"PK\x01\x02", e["vmade"], e["vneed"], e["flags"], e["method"],
                           e["mtime"], e["mdate"], e["crc"], e["csize"], e["usize"], len(e["name"]),
                           len(e["cextra"]), len(e["comment"]), 0, e["iattr"], e["eattr"], e["new_off"])
        out += e["name"] + e["cextra"] + e["comment"]
    cd_size = len(out) - cd_off
    out += struct.pack("<4s4H2IH", b"PK\x05\x06", 0, 0, len(entries), len(entries), cd_size, cd_off, 0)
    return bytes(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inp")
    ap.add_argument("out")
    ap.add_argument("--drmhwc", action="store_true")
    ap.add_argument("--min-sdk", type=int, default=35)
    a = ap.parse_args()
    raw = open(a.inp, "rb").read()
    entries, sigblock = read_zip(raw)
    print("%s: %d entries, signing block %d bytes" % (a.inp, len(entries), len(sigblock)))
    seen_payload = seen_manifest = False
    for e in entries:
        n = e["name"].decode()
        if e["method"] == 0:
            plain = e["data"]
        elif e["method"] == 8:
            plain = zlib.decompress(e["data"], -15)
        else:
            die("unsupported compression %d in %s" % (e["method"], n))
        if n == "apex_payload.img":
            if e["method"] != 0:
                die("apex_payload.img is compressed")
            print(" apex_payload.img:")
            plain = patch_payload(plain, a.drmhwc)
            e["data"] = plain
            seen_payload = True
        elif n == "AndroidManifest.xml":
            print(" AndroidManifest.xml:")
            plain, _ = patch_axml_min_sdk(plain, a.min_sdk)
            if e["method"] == 8:
                c = zlib.compressobj(9, zlib.DEFLATED, -15)
                e["data"] = c.compress(plain) + c.flush()
            else:
                e["data"] = plain
            seen_manifest = True
        e["crc"] = zlib.crc32(plain) & 0xFFFFFFFF
        e["usize"] = len(plain)
    if not seen_payload:
        die("no apex_payload.img (is this a .capex? unpack original_apex first)")
    if not seen_manifest:
        print(" note: no AndroidManifest.xml in this APEX")
    open(a.out, "wb").write(write_zip(entries, sigblock))
    print("wrote " + a.out)


if __name__ == "__main__":
    main()
