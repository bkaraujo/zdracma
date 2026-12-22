# infrastructure/ui/platform/linux

**Papel.** Cliente Wayland sem libwayland: formato de fio (`wire`), protocolos declarados à mão (`protocol`), sessão sem socket (`session`: bytes entram, requisições saem), teclado pelo mapa XKB do compositor, lido em Zig (`../xkb/`), clipboard, cursor, decoração própria, buffers em memória compartilhada, D-Bus mínimo para tema escuro, escolha Wayland × X11 (`backend.zig`).

**Restrições.** Chamadas ao sistema direto de `std.os.linux` (`system.zig`), sem libc; sessão e janela testáveis com compositor de mentira. Não importa a app.

**Encaixe na arquitetura.** Implementa o contrato de `../app.zig` no Linux; sem Wayland cai para `../x11/`.
