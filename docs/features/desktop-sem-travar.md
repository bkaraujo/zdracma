# Desktop sem travar

O que espera rede, banco ou disco sai da thread que desenha, em três filas: gravação, leitura e aparelho. A leitura usa conexão própria com a mesma sessão. Resposta de pergunta que já não vale é descartada.

Gravação sem resposta é conferida no livro relido, para não ser feita duas vezes.

No modo `client`, salvar não põe a tela em "Carregando": a resposta traz recalculado o que ela mostra, e até lá fica o que havia.

F5 (`standalone` e `client`) relê o que a janela mostra: o livro e os relatórios da tela, as listas de Escolher livro e de Livro e membros, ou a saúde na Administração. O que havia fica na tela até a resposta, e um aviso diz "Dados atualizados" ou por que não deu. Enquanto o livro é relido, gravar é recusado. No `client`, o servidor impõe uma pausa entre dois F5 ([`servidor-sob-carga.md`](servidor-sob-carga.md)): antes do fim dela nada é relido, e o aviso diz quanto falta.

## Código

- `module/dracma/src/main/infrastructure/http/client/screen_views.zig`
- `module/dracma/src/main/infrastructure/http/server/kept_views.zig`
- `module/dracma/src/main/infrastructure/ui/shell/runner.zig`
- `module/dracma/src/main/infrastructure/ui/shell/background.zig`
- `module/dracma/src/main/infrastructure/ui/shell/confirm.zig`
- `module/dracma/src/main/infrastructure/ui/shell/AGENTS.md`
