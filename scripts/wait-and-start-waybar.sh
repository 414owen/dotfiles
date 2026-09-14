#!/bin/sh

# Wait for PipeWire's PulseAudio-compatible server to be ready before
# starting Waybar.
#
# Waybar's pulseaudio module retries the connection in a loop and leaks a
# file descriptor on each failed attempt. Starting it before the server is
# listening therefore burns through the fd limit and Waybar dies with:
#     /run/user/1000/pulse: Too many open files
#
# Keep this script POSIX sh compatible. /bin/sh is dash on Void, where
# bash's `&>` is not understood: dash parses `pactl info &>/dev/null` as
# `pactl info &` (background) followed by `>/dev/null` (a no-op redirect
# that reports success), so `until` never loops and Waybar starts too early.

set -u

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
socket="$runtime_dir/pulse/native"

# Wait (bounded to ~10s) for the socket to appear.
i=0
while [ ! -S "$socket" ]; do
    i=$((i + 1))
    if [ "$i" -ge 100 ]; then
        echo "wait-and-start-waybar: timed out waiting for $socket" >&2
        break
    fi
    sleep 0.1
done

# Then wait (again bounded to ~10s) until the server actually answers.
i=0
while ! pactl info >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -ge 100 ]; then
        echo "wait-and-start-waybar: pactl never became ready" >&2
        break
    fi
    sleep 0.1
done

exec waybar -l warning >"$HOME/waybar.log" 2>&1
