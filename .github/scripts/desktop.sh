#!/usr/bin/env bash
# Opens dracma's window in the Wayland compositor of a desktop, with no screen, and waits for its first frame:
#   desktop.sh gnome|kde|xfce|xfce-x11 <dracma>
# GNOME is mutter, KDE is kwin_wayland and XFCE is labwc, the compositor of its Wayland session. xfce-x11 is xfwm4 on
# Xvfb, an X session with no Wayland, where dracma falls back to X11. <dracma> may be build/docker/desktop.sh, which
# runs the Docker image of the desktop: its log comes on the console, kept beside the file of the binary's.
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
  xfce-x11) Xvfb :77 -screen 0 1280x800x24 -nolisten tcp & ;;
  *) echo "unknown desktop: $desktop" >&2; exit 2 ;;
esac
compositor=$!
trap 'kill $compositor 2>/dev/null || true' EXIT
export DRACMA_LOG_FILE=$work/client.log
if [ "$desktop" = xfce-x11 ]; then
  for _ in $(seq 60); do [ -S /tmp/.X11-unix/X77 ] && break; sleep 1; done
  [ -S /tmp/.X11-unix/X77 ] || { echo "Xvfb did not open its socket" >&2; exit 1; }
  DISPLAY=:77 dbus-run-session -- xfwm4 --compositor=off &
  manager=$!
  trap 'kill $manager $compositor 2>/dev/null || true' EXIT
  sleep 2
  DISPLAY=:77 DRACMA_EXIT_AFTER_FRAME=1 DRACMA_LOG_LEVEL=debug timeout 60 "$dracma" client >> "$work/console.log" 2>&1 || true
  cat "$work/client.log" "$work/console.log" 2>/dev/null || true
  grep -qs "first frame presented, no error from the X server" "$work/client.log" "$work/console.log" || { echo "dracma drew no frame on X11" >&2; exit 1; }
  exit 0
fi
for _ in $(seq 60); do
  socket=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' -printf '%f\n' | head -n1)
  [ -n "$socket" ] && break
  sleep 1
done
[ -n "${socket:-}" ] || { echo "the $desktop compositor did not open a Wayland socket" >&2; exit 1; }
echo "$desktop compositor on $socket"
WAYLAND_DISPLAY=$socket DRACMA_EXIT_AFTER_FRAME=1 DRACMA_LOG_LEVEL=debug timeout 60 "$dracma" client >> "$work/console.log" 2>&1 || true
cat "$work/client.log" "$work/console.log" 2>/dev/null || true
grep -qs "first frame presented, no error from the compositor" "$work/client.log" "$work/console.log" || { echo "dracma drew no frame on $desktop" >&2; exit 1; }
