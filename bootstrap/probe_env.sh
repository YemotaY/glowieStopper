#!/bin/sh
# Memory probe: boot image, login, set foo bar, dump 0x500 and 0x600.
set -eu
cd "$(dirname "$0")/.."
IMG=build/desktop.img
MON=/tmp/qemu-probe-mon.sock
rm -f "$MON"
qemu-system-x86_64 -drive file=$IMG,format=raw,if=ide \
    -display none -vnc none \
    -monitor unix:$MON,server,nowait \
    </dev/null >/dev/null 2>&1 &
QPID=$!
# wait for socket
for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.3
    [ -S "$MON" ] && break
done
mon() { printf '%s\n' "$1" | socat - UNIX-CONNECT:"$MON"; }
keys() { for k in $1; do mon "sendkey $k" >/dev/null; sleep 0.08; done; }
keys "g l o w i e ret"
sleep 0.4
keys "s e t spc f o o spc b a r ret"
sleep 0.4
keys "g e t spc f o o ret"
sleep 0.4
echo "=== 0x0500 (input buffer) ==="
mon "xp /32bx 0x0500"
echo "=== 0x0600 (env slot 0) ==="
mon "xp /32bx 0x0600"
echo "=== 0x0640 (env slot 1) ==="
mon "xp /32bx 0x0640"
echo "=== registers ==="
mon "info registers" | head -6
mon "quit" >/dev/null 2>&1 || true
sleep 0.5
kill "$QPID" 2>/dev/null || true
wait 2>/dev/null || true
