#!/usr/bin/env python3
"""Take partitions out of Google's emulator system.img.

Some versions of that file are a plain "super" partition, others are a whole disk with the super
partition inside. This finds it, then lets lpunpack (unix3dgforce/lpunpack) do the work.

Usage: unpack_super.py <lpunpack.py> <system.img> <output folder> [partition ...]
"""
import importlib.util
import io
import os
import struct
import sys
from pathlib import Path

GEOMETRY = b"gDla"                  # magic of the partition list, 4096 bytes into a super partition
SPARSE = b"\x3a\xff\x26\xed"


def find_super(f):
    def at(offset, n):
        f.seek(offset)
        return f.read(n)

    if at(0, 4) == SPARSE or at(4096, 4) == GEOMETRY:
        return 0
    if at(512, 8) == b"EFI PART":
        lba, count, size = struct.unpack_from("<QII", at(512, 92), 72)
        for i in range(count):
            entry = at(lba * 512 + i * size, size)
            if entry[:16] == bytes(16):
                continue
            start = struct.unpack_from("<Q", entry, 32)[0] * 512
            if at(start + 4096, 4) == GEOMETRY:
                return start
    return None


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    lp, image, out, names = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
    f = open(image, "rb")
    offset = find_super(f)
    if offset is None:
        sys.exit(f"{image}: no super partition found ({os.path.getsize(image)} bytes)")
    print(f"super partition found at byte {offset}")

    class Part(io.RawIOBase):       # the image, seen from the start of the super partition
        name = image

        def seek(self, o, whence=0):
            return (f.seek(offset + o) if whence == 0 else f.seek(o, whence)) - offset

        def read(self, n=-1):
            return f.read(n)

        def tell(self):
            return f.tell() - offset

    spec = importlib.util.spec_from_file_location("lpunpack", lp)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["lpunpack"] = mod
    spec.loader.exec_module(mod)
    job = mod.LpUnpack(NAME=names or None, SUPER_IMAGE=image, OUTPUT_DIR=Path(out))
    if offset:
        job._fd.close()
        job._fd = Part()
    job.unpack()


main()
