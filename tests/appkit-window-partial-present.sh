#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
# Runs tests/appkit-window-partial-present.m and checks, at each step, that every pixel the
# window system shows of the window is the colour the step drew there. Usage:
#   appkit-window-partial-present.sh <command that runs appkit-window-partial-present>
# On Wayland (WAYLAND_DISPLAY and SWAYSOCK of a headless sway) it needs grim and swaymsg; on X11 ($DISPLAY
# without a window manager), ImageMagick's import. Both need python3.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

origin() {
    if [ -n "${SWAYSOCK:-}" ]; then
        swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "partial-present" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"], r["y"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))'
    else
        grep -m1 '^win ' "$out" | cut -d' ' -f3,4
    fi
}

shot() {
    if [ -n "${SWAYSOCK:-}" ]; then grim -t ppm "$1"; else import -window root -depth 8 "ppm:$1"; fi
}

status=0
for step in 0 1 2 3 4; do
    for _ in $(seq 600); do grep -q "^STEP $step\$" "$out" && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
    grep -q "^STEP $step\$" "$out" || { echo "FAIL: step $step never shown"; cat "$out"; exit 1; }
    sleep 0.3
    pos=$(origin)
    [ -n "$pos" ] || { echo "FAIL: no window"; cat "$out"; exit 1; }
    shot "$work/shot.ppm"
    python3 -I - "$work/shot.ppm" $pos $step <<'EOF' || status=1
import sys
path, x0, y0, step = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
steps = [[None, None], [(20, 20, 40, 40), None], [None, (120, 80, 30, 30)],
         [(60, 100, 20, 20), (120, 80, 30, 30)], [None, None]]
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
width, height = int(fields[1]), int(fields[2])
def colour(x, y):
    for rect, value in zip(steps[step], ((0, 0, 255), (0, 255, 0))):
        if rect and rect[0] <= x < rect[0] + rect[2] and rect[1] <= y < rect[1] + rect[3]:
            return value
    return (255, 0, 0)
wrong, first = 0, None
for y in range(150):
    for x in range(200):
        i = at + ((y0 + y) * width + x0 + x) * 3
        if tuple(data[i:i + 3]) != colour(x, y):
            wrong += 1
            first = first or (x, y, tuple(data[i:i + 3]), colour(x, y))
if wrong:
    print("FAIL: step %d: %d pixels differ, first at %s" % (step, wrong, first))
    sys.exit(1)
print("PASS: step %d" % step)
EOF
done
wait $pid
exit $status
