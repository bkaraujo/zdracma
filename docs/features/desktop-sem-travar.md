# Desktop sem travar

O que espera rede, banco ou disco sai da thread que desenha, em três filas: gravação, leitura e aparelho. A leitura usa conexão própria com a mesma sessão. Resposta de pergunta que já não vale é descartada.

Gravação sem resposta é conferida no livro relido, para não ser feita duas vezes.

No modo `client`, salvar não põe a tela em "Carregando": a resposta traz recalculado o que ela mostra, e até lá fica o que havia. No `standalone`, o mesmo: a tela é recalculada sobre o livro gravado, que está em memória, sem reler o banco.

F5 (`standalone` e `client`) relê o que a janela mostra: o livro e os relatórios da tela, as listas de Escolher livro e de Livro e membros, ou a saúde na Administração. O que havia fica na tela até a resposta, e um aviso diz "Dados atualizados" ou por que não deu. Enquanto o livro é relido, gravar é recusado. No `client`, o servidor impõe uma pausa entre dois F5 ([`servidor-sob-carga.md`](servidor-sob-carga.md)): antes do fim dela nada é relido, e o aviso diz quanto falta.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

- **Criar as filas:** `ui/run.zig:runWith` → `background.zig:start` → `background.zig:lane`
- **Um trabalho:** `runner.zig:submit` → `runner.zig:run`, fora da thread da janela → `runner.zig:finish` → `background.zig:wake`; na janela, `shell/app.zig:onDraw` → `shell/app.zig:drain` → `runner.zig:drain`
- **Uma pergunta de tela:** `runner.zig:ask` → `runner.zig:submit`; a tela tira a resposta com `runner.zig:take`
- **Ler uma tela:** `reported.zig:get` → no `client`, `remote_report_facade.zig:get`, que antes de pedir ao servidor procura em `screen_views.zig:take`
- **Gravar:** `shell/book.zig:write` → `shell/book.zig:send` → `shell/book.zig:work` → no `client`, `remote_ledger_store.zig:persist`, que pede as telas de `screen_views.zig:names`; o servidor as recalcula em `kept_views.zig:answer`, e `screen_views.zig:give` as guarda → `shell/book.zig:land`
- **Gravação sem resposta:** `shell/book.zig:work` lê o livro de novo; `shell/book.zig:land` → `shell/book.zig:kept` → `shell/book.zig:holds` → `shell/confirm.zig:holds` diz se a mudança já estava lá
- **F5:** `shell/app.zig:reload` → no `client`, `access/requests.zig:perform` → `remote_access_facade.zig:reload` → `POST /api/v1/reloads` → `access_routes.zig:reload`; liberado, `shell/app.zig:again` → `access/gate.zig:reload` e `shell/book.zig:reload`

## Código

- `module/dracma/src/main/infrastructure/http/client/screen_views.zig`
- `module/dracma/src/main/infrastructure/http/server/kept_views.zig`
- `module/dracma/src/main/infrastructure/ui/shell/runner.zig`
- `module/dracma/src/main/infrastructure/ui/shell/background.zig`
- `module/dracma/src/main/infrastructure/ui/shell/confirm.zig`
- `module/dracma/src/main/infrastructure/ui/shell/AGENTS.md`
