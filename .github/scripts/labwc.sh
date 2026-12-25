#!/bin/sh
# Inside a distribution's image: installs labwc and what desktop.sh needs, then opens $APPIMAGE in labwc with no screen
# up to its first frame (desktop.sh xfce). $DISTRO: arch or debian.
set -eu
case $DISTRO in
  debian)
    apt-get update -q
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends labwc bash findutils procps ;;
  arch)
    # pacman 7 downloads as its sandbox user, closed in with Landlock, which a container does not allow.
    if grep -q '^#DisableSandbox' /etc/pacman.conf; then
      sed -i 's/^#DisableSandbox/DisableSandbox/' /etc/pacman.conf
    elif ! grep -q '^DisableSandbox' /etc/pacman.conf; then
      sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
    fi
    pacman -Syu --noconfirm --needed labwc bash findutils procps-ng ;;
  *) echo "unknown distribution: $DISTRO" >&2; exit 2 ;;
esac
# Arch's labwc carries a file capability, beyond what a container may hold, so its exec is refused: it is taken off.
if command -v setcap > /dev/null; then setcap -r "$(command -v labwc)" 2> /dev/null || true; fi
exec bash .github/scripts/desktop.sh xfce "$APPIMAGE"
