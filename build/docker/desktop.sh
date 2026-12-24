#!/usr/bin/env sh
# Abre a imagem do desktop (`zig build docker`, `build/docker/AGENTS.md`) na tela deste computador:
#   build/docker/desktop.sh [client|standalone]
# Wayland quando há WAYLAND_DISPLAY (só o socket do compositor entra no container), senão X11 com DISPLAY (o
# /tmp/.X11-unix e o XAUTHORITY). Roda com o usuário de quem chama, que é o dono do socket, e na rede do host, para o
# client chegar ao server de dracma.client.api (http://localhost:5000). Os dados do aparelho ficam em
# ${XDG_DATA_HOME:-$HOME/.local/share}/dracma-docker; as tabelas de Compose (teclas mortas) vêm do
# /usr/share/X11/locale do host, só leitura. As variáveis DRACMA_* passam para dentro, menos DRACMA_LOG_FILE: o log
# vai para o console (`DRACMA_LOG_FILE=-` da imagem). DRACMA_DESKTOP_IMAGE troca a imagem (padrão dracma-desktop:latest).
set -eu

image=${DRACMA_DESKTOP_IMAGE:-dracma-desktop:latest}
data=${XDG_DATA_HOME:-$HOME/.local/share}/dracma-docker
mkdir -p "$data"

options="--rm --network host --user $(id -u):$(id -g) -e XDG_DATA_HOME=/data"
set -- -v "$data:/data" "$image" "$@"

if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    case $WAYLAND_DISPLAY in
        /*) socket=$WAYLAND_DISPLAY ;;
        *) socket=${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR, the folder of the Wayland socket}/$WAYLAND_DISPLAY ;;
    esac
    [ -S "$socket" ] || { echo "no Wayland socket at $socket" >&2; exit 1; }
    set -- -v "$socket:/tmp/runtime/wayland-0" -e XDG_RUNTIME_DIR=/tmp/runtime -e WAYLAND_DISPLAY=wayland-0 "$@"
elif [ -n "${DISPLAY:-}" ]; then
    set -- -v /tmp/.X11-unix:/tmp/.X11-unix:ro -e "DISPLAY=$DISPLAY" "$@"
    if [ -n "${XAUTHORITY:-}" ] && [ -f "$XAUTHORITY" ]; then
        set -- -v "$XAUTHORITY:/tmp/.Xauthority:ro" -e XAUTHORITY=/tmp/.Xauthority "$@"
    fi
else
    echo "neither WAYLAND_DISPLAY nor DISPLAY: there is no screen to open" >&2
    exit 1
fi

if [ -d /usr/share/X11/locale ]; then
    set -- -v /usr/share/X11/locale:/usr/share/X11/locale:ro "$@"
fi
# The time zone: the day of the app is the one of this computer.
if [ -f /etc/localtime ]; then
    set -- -v /etc/localtime:/etc/localtime:ro "$@"
fi
if [ -d /usr/share/zoneinfo ]; then
    set -- -v /usr/share/zoneinfo:/usr/share/zoneinfo:ro "$@"
fi
for name in TZ LANG LC_ALL LC_CTYPE $(env | sed -n 's/^\(DRACMA_[A-Z0-9_]*\)=.*/\1/p' | grep -v '^DRACMA_LOG_FILE$'); do
    if env | grep -q "^$name="; then set -- -e "$name" "$@"; fi
done

# shellcheck disable=SC2086 # options are words of their own
exec docker run $options "$@"
