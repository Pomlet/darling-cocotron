#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drags from the left to the right half of both rows of the "legacy-drag" window of
# tests/appkit-drag-default-source-mask-live.m with a virtual pointer (tests/wayland-virtual-pointer.c, in
# $VIRTUAL_POINTER). Checks that the source's default mask reaches the target, that the target's link
# answer is performed, though core Wayland has no link action, and that the source is told link; and that a
# link answer to a copy-only source is performed too (a QUIRK, see +_operationAnswered:forMask:); and that
# +[NSEvent mouseLocation] follows the drag, which the compositor reports to the data device, not the pointer.
# $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name a headless sway (darling-skills' wayland.sh).
# Usage:
#   appkit-drag-default-source-mask-wayland.sh <command that runs "appkit-drag-default-source-mask-live <seconds>">
# Needs swaymsg and python3.
set -u
pointer=${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}
work=$(mktemp -d)
out=$work/out vpout=$work/pointer
mkfifo "$work/fifo"
"$pointer" < "$work/fifo" > "$vpout" 2>&1 &
vp=$!
exec 3> "$work/fifo"
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do grep -q '^READY' "$vpout" && break; sleep 0.1; done
grep -q '^READY' "$vpout" || { echo "FAIL: no virtual pointer"; cat "$vpout"; exit 1; }

for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
swaymsg -q '[title="legacy-drag"] move position 100 100'
sleep 0.5

rect=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "legacy-drag" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"], r["y"], r["width"], r["height"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))')
[ -n "$rect" ] || { echo "FAIL: no window"; exit 1; }
set -- $rect
left=$(($1 + $3 / 4)) top=$2 width=$3 height=$4
drags=0
drag() { # row, y
    drags=$((drags + 1))
    echo "drag $left $2 $((width / 2)) 0" >&3
    for _ in $(seq 100); do [ "$(grep -c '^DRAGGED' "$vpout")" -ge $drags ] && break; sleep 0.1; done
    for _ in $(seq 50); do grep -q "^$1 SOURCE ended" "$out" && break; sleep 0.1; done
    sleep 0.5
}
# The content's rows: "copy-source" above, "default" below (the title bar shifts both by less than a quarter)
drag default $((top + height * 3 / 4))
drag copy-source $((top + height * 3 / 8))

status=0
check() { # name, expected line, actual line
    if [ "$3" = "$2" ]; then echo "PASS: $1: $3"
    else echo "FAIL: $1: '$3'; expected $2"; status=1; fi
}
check "default mask" "default TARGET mask=15" "$(grep '^default TARGET mask=' "$out" | head -1)"
check "drop" "default TARGET drop op=2 data=item" "$(grep '^default TARGET drop' "$out")"
check "mouse location follows the drag" "default TARGET mouse=1" "$(grep '^default TARGET mouse' "$out")"
check "source" "default SOURCE ended op=2" "$(grep '^default SOURCE ended' "$out")"
check "answer outside mask: mask" "copy-source TARGET mask=1" "$(grep '^copy-source TARGET mask=' "$out" | head -1)"
check "answer outside mask: drop" "copy-source TARGET drop op=2 data=item" "$(grep '^copy-source TARGET drop' "$out")"
check "answer outside mask: source" "copy-source SOURCE ended op=2" "$(grep '^copy-source SOURCE ended' "$out")"
kill $pid 2>/dev/null
wait $pid 2>/dev/null
[ $status = 0 ] || { echo "--- test output:"; cat "$out"; }
exit $status
