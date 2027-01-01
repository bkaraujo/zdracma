# infrastructure/ui/platform

**API pública.** `ui/platform.zig`: o contrato (`app`, `event`), `appearance` e o `main` de cada sistema (`linux`, `windows`, `android`). Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Fronteira com o sistema: janela, entrada, relógio, clipboard e apresentação. `app.zig` é o contrato que a plataforma roda (`event`, `draw`, `wake`, `Host`, `Frame`); `event.zig` são os eventos em tipos próprios; `placement.zig` posiciona a janela.

**Restrições.** Não importa `toolkit`, `widgets`, `shell` nem `screens`: recebe a app pela interface `app.zig`. Nada de Wayland/Win32 nos tipos do contrato.

**Encaixe na arquitetura.** Subdiretórios por sistema: `linux/` (Wayland), `x11/` (reserva), `windows/` e `android/` (vazios). `ui/run.zig` escolhe pelo `builtin.os.tag`.

`App.woken` é um descritor que o laço vigia junto com o socket (Wayland e X11): quando fica legível, chegou uma resposta
que o app esperava e um quadro é desenhado.
