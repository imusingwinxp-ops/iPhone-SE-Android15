#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compare the unpacked contents of two APEX/zip files (ignores compression and layout).
Usage: compare_apex.py A.apex B.apex"""
import hashlib, sys, zipfile


def digest(path):
    with zipfile.ZipFile(path) as z:
        return {i.filename: hashlib.sha256(z.read(i)).hexdigest() for i in z.infolist()}


a, b = digest(sys.argv[1]), digest(sys.argv[2])
same = True
for name in sorted(set(a) | set(b)):
    if a.get(name) != b.get(name):
        same = False
        print("DIFFERENT: %s" % name)
print("IDENTICAL CONTENTS" if same else "contents differ")
sys.exit(0 if same else 1)
