#!/bin/sh
# Inside a distribution's image: installs labwc and what desktop.sh needs, then opens $APPIMAGE in labwc with no screen
# up to its first frame (desktop.sh xfce). $DISTRO: arch, debian, void or void-musl.
set -eu
case $DISTRO in
  debian)
    apt-get update -q
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends labwc bash findutils procps ;;
  arch)
    # The ARM image comes with no keys of its own.
    { pacman-key --init && pacman-key --populate; } > /dev/null 2>&1 || true
    pacman -Syu --noconfirm --needed labwc bash findutils procps-ng ;;
  void | void-musl)
    xbps-install -Syu xbps
    xbps-install -Syu labwc bash findutils coreutils procps-ng ;;
  *) echo "unknown distribution: $DISTRO" >&2; exit 2 ;;
esac
exec bash .github/scripts/desktop.sh xfce "$APPIMAGE"
