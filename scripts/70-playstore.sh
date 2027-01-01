#!/bin/bash
# Optional: add the Google Play Store, taken from Google's own Android 15 emulator image (the version
# that includes it). Nothing from Google is in this repository: this downloads it onto your PC.
# Run it while Android is ON (Terminal C said BOOTED). It takes effect at the next boot.
#   scripts/70-playstore.sh          download and install
#   scripts/70-playstore.sh --check  after the reboot: is it there?
#   scripts/70-playstore.sh --id     show this phone's Google ID (only if Play says "not certified")
#   scripts/70-playstore.sh --off    switch it off again, from the next boot
source "$(dirname "$0")/env.sh"
set -E
W="$SE1_WORK/playstore"
D=/data/se1/playstore
export ANDROID_SERIAL=172.16.42.1:5555
trap 'echo "STOPPED at line $LINENO" >&2' ERR
stop() { trap - ERR; fail "$*"; }
a() { timeout 60 adb shell "$@" </dev/null 2>&1 | tr -d '\r'; }
timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
[ "$(a 'getprop sys.boot_completed' || true)" = 1 ] || stop "Android must be on and connected"
timeout 15 adb root >/dev/null 2>&1 || true; sleep 4; timeout 10 adb connect $ANDROID_SERIAL >/dev/null || true
case "${1:-}" in
  --check)
    echo "store app: $(a 'pm path com.android.vending' || true)"
    a 'dumpsys package com.android.vending | grep -E "versionName|INSTALL_PACKAGES: granted" | sort -u | head -4; dmesg | grep "se1: added"; logcat -d -b crash | grep -A4 "com.android.vending" | head -20' || true
    exit 0 ;;
  --id)
    echo "Keep this number private. Register it at https://www.google.com/android/uncertified"
    a "sqlite3 /data/data/com.google.android.gsf/databases/gservices.db \"select value from main where name='android_id'\""; exit 0 ;;
  --off) a "rm -f $D/dirs"; ok "off from the next boot"; exit 0 ;;
  "") ;;
  *) stop "unknown option $1" ;;
esac
mkdir -p "$W"; cd "$W"
if [ ! -s Phonesky.apk ] || [ ! -s perms.xml ]; then
  say "Finding Google's image"
  python3 - <<'PY'
import urllib.request as u, urllib.parse as p, xml.etree.ElementTree as E, re, sys
G='https://dl.google.com/android/repository/'
def get(x):
    try: return u.urlopen(x,timeout=40).read()
    except Exception: return None
sites=[]
for n in (6,5,4,3):
    t=get(G+f'addons_list-{n}.xml')
    if t:
        sites=[p.urljoin(G,e.text.strip()) for e in E.fromstring(t).iter() if e.tag.split('}')[-1]=='url' and 'sys-img' in (e.text or '')]
        if sites: break
best=None
for s in sites:
    if not re.search('playstore|ps16k|google_apis',s): continue
    t=get(s)
    if not t: continue
    r=E.fromstring(t); lic={l.get('id'):l.text for l in r.iter('license')}
    for k in r.iter('remotePackage'):
        m=re.fullmatch(r'system-images;android-35;(google_apis_playstore\w*);arm64-v8a',k.get('path',''))
        if not m: continue
        c=k.find('.//archive/complete'); ul=k.find('uses-license')
        x=('ps16k' in m[1], k.get('path'), p.urljoin(s,c.findtext('url').strip()), c.findtext('checksum').strip(), c.findtext('size').strip(), lic.get(ul.get('ref') if ul is not None else '') or '')
        if best is None or x[0]>best[0]: best=x
if not best: sys.exit('no Play Store image found in the list from Google')
open('image.txt','w').write('\n'.join(best[1:5])+'\n'); open('licence.txt','w').write(best[5])
print(best[1], round(int(best[4])/1e9,2),'GB')
PY
  { read -r NAME; read -r URL; read -r SUM; read -r SIZE; } < image.txt
  if [ -s licence.txt ] && [ ! -f accepted ]; then
    cat licence.txt
    printf '\nThis is Google'"'"'s licence for the download (also in %s/licence.txt).\nDo you accept it? (y/n) ' "$W"
    read -r y </dev/tty; [ "$y" = y ] || stop "licence not accepted"; touch accepted
  fi
  need=$((SIZE/1000000 + 7000)); [ -f system.img ] && need=3500
  free=$(df -Pm "$W" | awk 'NR==2{print $4}')
  [ "$free" -ge "$need" ] || stop "needs about $((need/1000)) GB free for a while (most is deleted afterwards), you have $((free/1000)) GB"
  if [ ! -f system.img ]; then
    say "Downloading $NAME from Google"
    wget -c -q --show-progress -O image.zip "$URL"
    [ "$(sha1sum image.zip | cut -d' ' -f1)" = "$SUM" ] || { rm -f image.zip; stop "the download was damaged: run this again"; }
    IN=$(unzip -Z1 image.zip | grep '/system\.img$' | head -1) || true; [ -n "$IN" ] || stop "no system.img in the download"
    unzip -p image.zip "$IN" | cp --sparse=always /dev/stdin system.part; mv system.part system.img; rm -f image.zip
  fi
  say "Taking out the store app (asks for your password: it opens Google's files read-only)"
  [ -d "$SE1_WORK/lpunpack" ] || git clone -q --depth 1 https://github.com/unix3dgforce/lpunpack "$SE1_WORK/lpunpack"
  mkdir -p mnt part; rm -f part/* perms.raw Phonesky.part
  mountpoint -q mnt && sudo umount mnt
  for part in product system_ext system; do
    python3 "$SE1_REPO/tools/unpack_super.py" "$SE1_WORK/lpunpack/lpunpack.py" system.img part $part || { [ $part = system ] && stop "could not unpack the image"; continue; }
    sudo mount -o loop,ro part/$part.img mnt || stop "could not open $part"
    F=$(sudo find mnt -iname 'Phonesky*.apk*' -size +5M -printf '%s %p\n' | sort -rn | head -1 | cut -d' ' -f2-) || true
    if [ -n "$F" ]; then
      ok "found ${F#mnt} in $part"
      case "$F" in *.gz) sudo cat "$F" | gunzip > Phonesky.part ;; *) sudo cat "$F" > Phonesky.part ;; esac
    fi
    { sudo grep -rlE 'privapp-permissions +package="com\.android\.vending"' mnt --include=*.xml 2>/dev/null || true; } | while read -r x; do sudo cat "$x"; echo; done >> perms.raw
    sudo umount mnt; rm -f part/*
    [ -s Phonesky.part ] && [ -s perms.raw ] && break
  done
  [ -s Phonesky.part ] || stop "the store app was not in the image"
  python3 - <<'PY'
import re,sys
t=open('perms.raw',errors='replace').read()
b=re.findall(r'<privapp-permissions\s+package="com\.android\.vending"\s*>(.*?)</privapp-permissions>',t,re.S)
n=sorted(set(re.findall(r'<permission\s+name="([^"]+)"',' '.join(b))))
if len(n)<5: sys.exit('permission list not found')
open('perms.xml','w').write('<?xml version="1.0" encoding="utf-8"?>\n<permissions>\n<privapp-permissions package="com.android.vending">\n'+''.join(f'<permission name="{x}"/>\n' for x in n)+'</privapp-permissions>\n</permissions>\n'); print(len(n),'store permissions')
PY
  unzip -tq Phonesky.part >/dev/null || stop "the store app is damaged"
  mv Phonesky.part Phonesky.apk; rm -f system.img perms.raw; rmdir mnt part 2>/dev/null || true
fi

say "Putting it on the phone"
OLD=$(a 'pm path com.android.vending' | sed -n 's/^package://p' | head -1) || true
HID=$(a "find $D -type c 2>/dev/null" | head -1) || true    # placeholder hidden by an earlier run
a "rm -rf $D; mkdir -p $D/product/priv-app/Phonesky $D/product/etc/permissions"
timeout 300 adb push Phonesky.apk $D/product/priv-app/Phonesky/Phonesky.apk | tail -1
timeout 30 adb push perms.xml $D/product/etc/permissions/privapp-permissions-se1-play.xml | tail -1
DIRS="product/priv-app product/etc/permissions"
# the image has a small placeholder with the same name: hide it
case "$OLD" in
  /data/app/*|""|/product/priv-app/Phonesky/*) if [ -n "$HID" ]; then OLD="${HID#"$D"}/x.apk"; else OLD=; fi ;;
esac
case "$OLD" in
  /product/*|/system/*|/system_ext/*)
    s=$(dirname "$OLD"); p=$(dirname "$s"); p=${p#/}; echo "hiding Google's placeholder $s"
    a "mkdir -p $D/$p; mknod $D/$p/$(basename "$s") c 0 0"
    case " $DIRS " in *" $p "*) ;; *) DIRS="$DIRS $p" ;; esac ;;
esac
# Android refuses to run an app file that others can write to
a "echo '$DIRS' > $D/dirs; find $D -type d -exec chmod 755 {} +; find $D -type f -exec chmod 644 {} +; sync"
[ "$(a "stat -c %s $D/product/priv-app/Phonesky/Phonesky.apk")" = "$(stat -c %s Phonesky.apk)" ] || stop "the copy on the phone is not complete"
ok "ready: shut Android down, then boot it again"
