# Desktop sem travar

O que espera rede, banco ou disco sai da thread que desenha, em três filas: gravação, leitura e aparelho. A leitura usa conexão própria com a mesma sessão. Resposta de pergunta que já não vale é descartada.

Gravação sem resposta é conferida no livro relido, para não ser feita duas vezes.

## Código

- `module/dracma/src/main/infrastructure/ui/shell/runner.zig`
- `module/dracma/src/main/infrastructure/ui/shell/background.zig`
- `module/dracma/src/main/infrastructure/ui/shell/confirm.zig`
- `module/dracma/src/main/infrastructure/ui/shell/AGENTS.md`
