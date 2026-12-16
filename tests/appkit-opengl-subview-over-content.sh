#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
# Runs tests/appkit-opengl-subview-over-content.m and checks that every pixel the window system shows of
# the window is the OpenGL view's green, or the subviews' red and half blue over black where the program's
# SDK puts the subviews over the OpenGL content, and black where the opaque window holds transparent
# pixels. Usage:
#   appkit-opengl-subview-over-content.sh <command that runs appkit-opengl-subview-over-content>
# Needs WAYLAND_DISPLAY and SWAYSOCK of a headless sway, grim, swaybg, swaymsg and python3.
set -u
work=$(mktemp -d)
out=$work/out
# A white desktop, so that whatever of it shows through the window is told apart from black.
swaybg -c '#ffffff' > /dev/null 2>&1 &
background=$!
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid $background 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 600); do grep -q '^STEP 0$' "$out" && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
grep -q '^STEP 0$' "$out" || { echo "FAIL: never shown"; cat "$out"; exit 1; }
sleep 0.3
pos=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "opengl-subview" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"], r["y"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))')
[ -n "$pos" ] || { echo "FAIL: no window"; cat "$out"; exit 1; }
grim -t ppm "$work/shot.ppm"
python3 -I - "$work/shot.ppm" $pos "$(grep -m1 '^SDK ' "$out" | cut -d' ' -f2)" <<'EOF'
import sys
path, x0, y0, order = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
data = open(path, "rb").read()
fields, at = [], 0
while len(fields) < 4:
    while data[at:at + 1].isspace(): at += 1
    if data[at:at + 1] == b"#":
        at = data.index(b"\n", at)
        continue
    end = at
    while not data[end:end + 1].isspace(): end += 1
    fields.append(data[at:end]); at = end
at += 1
width = int(fields[1])
def colour(x, y):
    if x >= 200:
        return (0, 0, 0)
    if order == "below" and 60 <= x < 140 and 50 <= y < 90:
        return (255, 0, 0)
    if order == "below" and 150 <= x < 190 and 110 <= y < 140:
        return (0, 0, 128)
    return (0, 255, 0)
wrong, first = 0, None
for y in range(150):
    for x in range(300):
        i = at + ((y0 + y) * width + x0 + x) * 3
        if any(abs(a - b) > 2 for a, b in zip(data[i:i + 3], colour(x, y))):
            wrong += 1
            first = first or (x, y, tuple(data[i:i + 3]), colour(x, y))
if wrong:
    print("FAIL: OpenGL content %s the window: %d pixels differ, first at %s" % (order, wrong, first))
    sys.exit(1)
print("PASS: OpenGL content %s the window" % order)
EOF
status=$?
wait $pid
exit $status
