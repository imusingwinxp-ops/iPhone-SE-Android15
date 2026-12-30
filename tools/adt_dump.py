#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Print nodes of an Apple device tree (ADT), e.g. Firmware/all_flash/DeviceTree.n69ap.im4p from an IPSW.
Usage: adt_dump.py DeviceTree.n69ap.im4p [name-filter ...]   (needs: sudo apt install lzfse)"""
import sys, struct, string
def der(b, i):
    t = b[i]; i += 1; l = b[i]; i += 1
    if l & 0x80:
        n = l & 0x7f; l = int.from_bytes(b[i:i+n], 'big'); i += n
    return t, i, l
def im4p_payload(b):
    t, i, l = der(b, 0)            # SEQUENCE
    for _ in range(3):             # "IM4P", type, description
        t, i, l = der(b, i); i += l
    t, i, l = der(b, i)            # OCTET STRING payload
    return b[i:i+l]
def val(v):
    if len(v) and all(c in string.printable.encode() for c in v.rstrip(b'\0')) and v.rstrip(b'\0'):
        return '"' + v.rstrip(b'\0').decode().replace('\0', '|') + '"'
    if len(v) % 4 == 0 and len(v) <= 64:
        return '<' + ' '.join('0x%x' % x for x in struct.unpack('<%dI' % (len(v)//4), v)) + '>'
    return v[:48].hex() + ('...(%d bytes)' % len(v) if len(v) > 48 else '')
def walk(b, o, path, out):
    np_, nc = struct.unpack_from('<II', b, o); o += 8
    props = {}
    for _ in range(np_):
        name = b[o:o+32].split(b'\0')[0].decode(); sz = struct.unpack_from('<I', b, o+32)[0] & 0x7fffffff
        props[name] = b[o+36:o+36+sz]; o += 36 + ((sz + 3) & ~3)
    p = path + '/' + props.get('name', b'?').rstrip(b'\0').decode()
    out.append((p, props))
    for _ in range(nc): o = walk(b, o, p, out)
    return o
b = open(sys.argv[1], 'rb').read()
if b'IM4P' in b[:16]: b = im4p_payload(b)
if b[:4] == b'bvx2':
    import subprocess
    import tempfile, os
    td = tempfile.mkdtemp()
    open(os.path.join(td, 'p.lzfse'), 'wb').write(b)
    subprocess.run(['lzfse', '-decode', '-i', os.path.join(td, 'p.lzfse'), '-o', os.path.join(td, 'p.adt')], check=True)
    b = open(os.path.join(td, 'p.adt'), 'rb').read()
if b[:4] == b'comp': sys.exit('payload is lzss-compressed - tell Claude')
nodes = []; walk(b, 0, '', nodes)
pat = sys.argv[2:] or ['spi', 'multi-touch', 'touch', 'chestnut', 'pmu', 'display-pmu']
for p, props in nodes:
    if any(k in p.lower() for k in pat):
        print('== ' + p)
        for k, v in props.items():
            if k == 'multi-touch-calibration': print('   %s: (%d bytes)' % (k, len(v))); continue
            print('   %s = %s' % (k, val(v)))
