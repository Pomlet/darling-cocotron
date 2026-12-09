#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
# Host harness for nsopenglcontext-setview-keeps-drawable (x11 backend, Xvfb with
# a window manager on $DISPLAY). Usage: harness.sh <host path of compiled test>
# Runs the test in the guest, grabs the newest window and exits 0 if its left
# half is red and its right half blue.
set -u
prog=$1
timeout -s KILL 60 darling shell "/Volumes/SystemRoot$prog" </dev/null > /dev/null 2>&1 &
sleep 10
w=$(xdotool search --class "" | tail -1)
import -window "$w" /dev/shm/svkeep.$$.png
python3 - /dev/shm/svkeep.$$.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
width, height = im.size
left = im.getpixel((width // 4, height // 2))
right = im.getpixel((3 * width // 4, height // 2))
ok = left == (255, 0, 0) and right == (0, 0, 255)
print("PASS" if ok else "FAIL: left %r right %r" % (left, right))
sys.exit(0 if ok else 1)
PY
rc=$?
rm -f /dev/shm/svkeep.$$.png
wait
exit $rc
