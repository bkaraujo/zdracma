# infrastructure/ui/platform/linux

**Papel.** Cliente Wayland sem libwayland: formato de fio (`wire`), protocolos declarados à mão (`protocol`), sessão sem socket (`session`: bytes entram, requisições saem), teclado pelo mapa XKB do compositor, lido em Zig (`../xkb/`), clipboard, cursor, decoração própria, buffers em memória compartilhada, D-Bus mínimo para tema escuro, escolha Wayland × X11 (`backend.zig`).

**Restrições.** Chamadas ao sistema direto de `std.os.linux` (`system.zig`), sem libc; sessão e janela testáveis com compositor de mentira. Não importa a app.

**Tamanho inicial.** O do monitor (`../placement.zig`, `wayland`): nunca menos de 960×640 lógicos, até o tamanho do monitor. O `wl_output.scale` é inteiro: 1,5 chega como 2, e o monitor parece menor do que é (observado).

**Encaixe na arquitetura.** Implementa o contrato de `../app.zig` no Linux; sem Wayland cai para `../x11/`.

**Ícone na barra de tarefas** (pedido do dono, 30/12/2026). No Wayland o ícone vem do `.desktop` com o nome do `app_id`, não da janela: `launcher.zig` grava, antes de abrir a janela, `applications/br.comunidade.dracma.desktop` e `icons/hicolor/256x256/apps/br.comunidade.dracma.png` em `$XDG_DATA_HOME` (ou `~/.local/share`), só se faltarem ou mudarem. `Exec` é o último binário executado (o próprio arquivo, no AppImage), com o modo do argumento. Com `DRACMA_CONFIG` nada é gravado: o atalho abriria outra configuração. Falha ao gravar só é logada. `icon.png` (256×256) sai do `docs/logo.jpeg`.
