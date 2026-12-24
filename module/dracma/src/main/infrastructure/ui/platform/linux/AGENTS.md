# infrastructure/ui/platform/linux

**Papel.** Cliente Wayland sem libwayland: formato de fio (`wire`), protocolos declarados à mão (`protocol`), sessão sem socket (`session`: bytes entram, requisições saem), teclado pelo mapa XKB do compositor, lido em Zig (`../xkb/`), clipboard, cursor, decoração própria, buffers em memória compartilhada, D-Bus mínimo para tema escuro, escolha Wayland × X11 (`backend.zig`).

**Restrições.** Chamadas ao sistema direto de `std.os.linux` (`system.zig`), sem libc; sessão e janela testáveis com compositor de mentira. Não importa a app.

**Tamanho inicial.** O do monitor (`../placement.zig`, `wayland`): nunca menos de 960×640 lógicos, até o tamanho do monitor. O `wl_output.scale` é inteiro: 1,5 chega como 2, e o monitor parece menor do que é (observado).

**Encaixe na arquitetura.** Implementa o contrato de `../app.zig` no Linux; sem Wayland cai para `../x11/`.
