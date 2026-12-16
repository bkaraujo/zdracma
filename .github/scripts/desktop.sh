#!/usr/bin/env bash
# Opens dracma's window in the Wayland compositor of a desktop, with no screen, and waits for its first frame:
#   desktop.sh gnome|kde|xfce <dracma>
# GNOME is mutter, KDE is kwin_wayland and XFCE is labwc, the compositor of its Wayland session.
set -euo pipefail
desktop=$1
dracma=$(realpath "$2")
work=$(mktemp -d)
export XDG_RUNTIME_DIR=$work/run XDG_DATA_HOME=$work/data HOME=$work/home
mkdir -m 700 "$XDG_RUNTIME_DIR" && mkdir -p "$XDG_DATA_HOME" "$HOME"
unset WAYLAND_DISPLAY DISPLAY
case $desktop in
  gnome) dbus-run-session -- mutter --headless --wayland --no-x11 --virtual-monitor 1280x800 & ;;
  kde) dbus-run-session -- kwin_wayland --virtual --width 1280 --height 800 & ;;
  xfce) WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 labwc & ;;
  *) echo "unknown desktop: $desktop" >&2; exit 2 ;;
esac
compositor=$!
trap 'kill $compositor 2>/dev/null || true' EXIT
for _ in $(seq 60); do
  socket=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' -printf '%f\n' | head -n1)
  [ -n "$socket" ] && break
  sleep 1
done
[ -n "${socket:-}" ] || { echo "the $desktop compositor did not open a Wayland socket" >&2; exit 1; }
echo "$desktop compositor on $socket"
export DRACMA_LOG_FILE=$work/client.log
WAYLAND_DISPLAY=$socket DRACMA_EXIT_AFTER_FRAME=1 DRACMA_LOG_LEVEL=debug timeout 60 "$dracma" client || true
cat "$work/client.log"
grep -q "first frame presented, no error from the compositor" "$work/client.log" || { echo "dracma drew no frame on $desktop" >&2; exit 1; }
