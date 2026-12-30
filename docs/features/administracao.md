# Administração

Saúde do processo (pool, threads, conexões, pedidos, avisos). Só para os CPFs de `dracma.admin.cpfs` e, no `server`, o administrador inicial. A senha é pedida de novo e o modo dura `dracma.admin.sudo_ms`.

Duas abas. **Saúde** é o que está acima. **Manutenção** tem Recalcular totalizadores: soma de novo os lançamentos por conta e mês, corrige o que difere em `finance.account_month` e mostra o último recálculo desde que o processo começou (livros conferidos, somas corrigidas, duração). O CRUD já mantém os totais; o botão serve para conferir ou depois de mexer no banco por fora. Soma corrigida vira aviso no log, só com contagens. No `server`, todos os livros; no `standalone`, os que o usuário grava. Uma transação por livro.

## Código

- `module/dracma/src/main/domain/admin/`
- `module/dracma/src/main/application/usecases/admin_use_case.zig`
- `module/dracma/src/main/application/usecases/recounts.zig`
- `module/dracma/src/main/infrastructure/persistence/totals_recount.zig`
- `module/dracma/src/main/infrastructure/ui/screens/admin/`
- `module/dracma/src/main/infrastructure/http/server/admin_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/server_probe.zig`
- `module/dracma/src/web/admin.js`
