# Conflitos

Lançamento que não pôde ser aplicado (conta excluída sem destino, ou escrito num mês que outro dispositivo fechou) fica numa fila. Pode ser gravado de novo ou descartado; descartar só tira da fila.

Desktop e web fazem o mesmo: um clique escolhe a linha, Gravar de novo ou Descartar (que pergunta antes).

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Como um lançamento entra na fila:** `reduce/apply.zig:receive` → `reduce/apply.zig:apply` → a regra do tipo de mudança (arquivos `apply_*` de `domain/replication/reduce/`) guarda em `held` o que não cabe mais no livro.

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ver os Conflitos:** `conflicts.js:draw` → `GET /conflicts` → `screen_routes.zig:conflicts` → `review_use_case.zig:held`
- **Tentar de novo:** `conflicts.js:retry` → `POST /conflicts/{transaction}/retry` → `screen_routes.zig:retryConflict` → *gravar* → `change_use_case.zig:retry`
- **Descartar:** `conflicts.js:discard` → `DELETE /conflicts/{transaction}` → `screen_routes.zig:discardConflict` → *gravar* → `change_use_case.zig:discard`

**Desktop**

- **Ver os Conflitos:** `conflicts.zig:build`, direto da réplica do livro aberto
- **Tentar de novo:** `conflicts.zig:foot` → `actions.zig:retry`
- **Descartar:** `conflicts.zig:overlays` → `conflict_discard.zig:build` (confirma) → `actions.zig:discard`

## Código

- `module/dracma/src/main/domain/replication/reduce.zig`
- `module/dracma/src/main/application/usecases/review_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/conflicts.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/conflicts.js`
