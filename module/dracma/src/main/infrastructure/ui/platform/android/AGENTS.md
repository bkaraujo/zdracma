# infrastructure/ui/platform/android

**Papel.** Ponto de entrada do cliente Android (`main.zig`), ainda vazio até a janela existir.

**Restrições.** Compila no `zig build cross`; não pode quebrar as outras plataformas.

**Encaixe na arquitetura.** Escolhido por `ui/run.zig` quando `builtin.abi.isAndroid()`.
