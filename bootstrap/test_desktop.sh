#!/bin/sh
# Interactive QEMU harness: boot desktop.img, drive it via the monitor.
set -eu
cd "$(dirname "$0")/.."
IMG=build/desktop.img
MON=/tmp/qemu-mon.sock
LOG=/tmp/qemu-desktop.log
PID=/tmp/qemu-desktop.pid
rm -f "$MON" "$LOG" "$PID"

qemu-system-x86_64 \
    -drive file=$IMG,format=raw,if=ide \
    -display none -vnc none \
    -monitor unix:$MON,server,nowait \
    -pidfile $PID \
    -D $LOG -d int,cpu_reset \
    </dev/null >/dev/null 2>&1 &
sleep 2

mon() { printf '%s\n' "$1" | socat - UNIX-CONNECT:$MON >/dev/null 2>&1; }
keys() {
    for k in $1; do
        mon "sendkey $k"
        sleep 0.08
    done
}
screendump() {
    mon "screendump /tmp/shot-$1.ppm"
    sleep 0.8
    magick /tmp/shot-$1.ppm /tmp/shot-$1.png 2>/dev/null
}

# Login.
keys "g l o w i e ret"
sleep 0.5

# Set / get / env.
keys "s e t spc f o o spc b a r ret"
keys "s e t spc k e y spc v a l u e ret"
keys "e n v ret"
keys "g e t spc f o o ret"
screendump env

# Run built-in hello script.
keys "r u n spc h e l l o ret"
sleep 0.5
screendump hello

# Enter IDE, type a few chars, F5 run, F10 quit.
keys "i d e ret"
sleep 0.5
screendump ide_blank
keys "e c h o spc h i ret v e r"
sleep 0.3
screendump ide_typed
mon "sendkey f5"   # run
sleep 1
screendump ide_ran
keys "r ret"        # dismiss any prompt? no-op here
sleep 0.3
# Back to shell, now test 3-strike lockout.
keys "l o g o u t ret"
sleep 0.3
keys "w r o n g ret"
keys "w r o n g ret"
keys "w r o n g ret"
sleep 0.5
screendump lockout

mon "quit" || true
sleep 1
kill "$(cat $PID 2>/dev/null)" 2>/dev/null || true

echo "--- screenshots ---"
ls -la /tmp/shot-*.png
echo "--- qemu exception count ---"
grep -c "check_exception" $LOG || true
