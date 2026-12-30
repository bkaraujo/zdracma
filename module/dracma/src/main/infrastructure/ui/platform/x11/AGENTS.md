# infrastructure/ui/platform/x11

**Papel.** Reserva onde não há Wayland: X11 direto no socket (sem Xlib/xcb): setup com `MIT-MAGIC-COOKIE-1`, sessão, propriedades (`Xft.dpi`), RandR, MIT-SHM, clipboard por seleções, entrada, janela.

**Restrições.** Mesmo contrato de `../app.zig`; teclado compartilha `../xkb/` (o mapa vem das tabelas do servidor: `GetKeyboardMapping` e `GetModifierMapping`). Sem decoração própria, sem `INCR`, só socket Unix.

**Encaixe na arquitetura.** Escolhido por `../linux/backend.zig` se houver `DISPLAY` e não `WAYLAND_DISPLAY`.

**Ícone.** A janela leva o logo em `_NET_WM_ICON` (`images.window_icon`, 64×64); se não couber numa requisição, abre sem ele.
