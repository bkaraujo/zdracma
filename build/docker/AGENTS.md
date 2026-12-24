# build/docker

Imagens Docker do `dracma` (pedido do dono, 22/12/2026, com a imagem "em Zig"): `zig build docker` escreve
`zig-out/docker/dracma-server-<cpu>.tar` e `zig-out/docker/dracma-desktop-<cpu>.tar` (x86_64 e aarch64;
`-Ddocker-cpu=` faz uma CPU só), que `docker load -i` (ou `podman load -i`) carrega como `dracma-server:latest` e
`dracma-desktop:latest`. Sem Dockerfile nem `docker build`: o arquivo é escrito por `build/module/docker.zig` com
`build/tools/oci.zig` (layout OCI 1.0 e o `manifest.json` do `docker save`, uma camada tar sem compressão, mesma entrada
dá os mesmos digests). Nada é publicado em registro.

## O que a imagem tem

Só a camada com `/opt/dracma`: o binário do `zig build musl` (estático, não carrega biblioteca), as mensagens em
`/opt/dracma/module/dracma/src/resources` e o `application.yaml` da imagem, mais `/tmp` aberto a todos. Sem shell,
libc nem `/etc`: `docker exec` não tem o que rodar. Usuário 65532:65532, `HOME=/tmp`, `DRACMA_LOG_FILE=-` (o log vai
para o console: `docker logs`). Ponto de entrada `/opt/dracma/dracma`; o comando é o modo (`server` ou `client`), e
outro argumento troca (`docker run ... dracma-desktop standalone`).

| Arquivo | Papel |
|---|---|
| `server.yaml` | `application.yaml` do server: modo `server`, `http.address: 0.0.0.0` na porta 5000, banco no host `postgres` (o serviço do compose) |
| `desktop.yaml` | `application.yaml` do desktop: modo `client` do server de `http://localhost:5000` |
| `compose.yaml` | o server com o PostgreSQL 16 do espelho da AWS (não do Docker Hub), senha em `DRACMA_DB_PASSWORD`, porta 5000 no host; o HTTPS fica no proxy reverso da frente |
| `desktop.sh` | abre o desktop na tela do host (abaixo) |

Outro `application.yaml` entra montado no lugar (`-v ./meu.yaml:/opt/dracma/application.yaml:ro`) ou por
`DRACMA_CONFIG`; o `i18n.directory` dele precisa ser absoluto (`/opt/dracma/module/dracma/src/resources`). A senha do
banco nunca vai no arquivo: só `DRACMA_DB_PASSWORD`.

## Server

```sh
zig build docker -Ddocker-cpu=x86_64 -Doptimize=ReleaseSafe
docker load -i zig-out/docker/dracma-server-x86_64.tar
DRACMA_DB_PASSWORD=... docker compose -f build/docker/compose.yaml up -d
```

O dono do banco é o superusuário da imagem do PostgreSQL, então tem o `CREATEROLE` que as migrações pedem. Com outro
banco: `docker run -p 5000:5000 -e DRACMA_DB_PASSWORD=... -v ./server.yaml:/opt/dracma/application.yaml:ro dracma-server`.

## Desktop

`build/docker/desktop.sh [client|standalone]` roda a imagem com o usuário de quem chama (o dono do socket), na rede do
host (o client chega a `localhost:5000`), com:
- Wayland, quando há `WAYLAND_DISPLAY`: só o socket do compositor entra (`/tmp/runtime/wayland-0`);
- senão X11: `/tmp/.X11-unix` e o `XAUTHORITY`, só leitura;
- os dados do aparelho em `${XDG_DATA_HOME:-$HOME/.local/share}/dracma-docker` (`/data` dentro);
- o `/usr/share/X11/locale` do host, só leitura, para as tabelas de Compose (teclas mortas; sem ele `é` e `ã` por tecla
  morta não saem);
- o `/etc/localtime` e o `/usr/share/zoneinfo` do host, só leitura, para o "hoje" ser o deste computador (sem eles, UTC);
- `TZ`, `LANG`, `LC_*` e as `DRACMA_*` do host, menos `DRACMA_LOG_FILE`.

Renderizador da CPU, como no AppImage (os drivers Vulkan do sistema são de glibc). As fontes vêm embutidas no binário; o
mapa do teclado vem do compositor ou do servidor X.

## CI

Job `docker` (x86_64 e aarch64): `zig build docker`, `docker load`, arquitetura e usuário das imagens, o server no
compose respondendo em HTTP/1.1 e HTTP/2 de fora do container, e o primeiro quadro do desktop no labwc sem tela. No job
`desktops`, a imagem do desktop abre também no GNOME, KDE, XFCE Wayland e X11 (`.github/scripts/desktop.sh`, que aceita
`build/docker/desktop.sh` no lugar do binário).
