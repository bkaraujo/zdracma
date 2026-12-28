# infrastructure/ui/screens/facade

Facades das telas (porta de entrada da `application`). A tela só enxerga estes tipos; quem monta a aplicação (`standalone.zig`, `client_mode.zig`) escolhe a implementação e a entrega a `ui/run.zig: runWith` (`Facades`).

| Arquivo | Papel |
|---|---|
| `settings_facade.zig`, `local/local_settings_facade.zig` | Configuração (mesmo padrão). |
| `application/ports/admin_facade.zig`, `local/local_admin_facade.zig` | Administração: quanto falta do modo administrador, entrar com a senha digitada de novo, sair, e a saúde pronta para mostrar. A local guarda o modo em memória e confere a senha abrindo uma conexão com o papel do usuário; a do client é `infrastructure/http/client/remote_admin_facade.zig`. Fora do modo, o relatório volta como `admin.sudo.required`. |
| `application/ports/access_facade.zig`, `local/local_access_facade.zig` | Telas de acesso: `claim` (`Reach`: `ready`, `in_use` com a trava do banco, `offline` com o servidor fora do ar), entrar/sair, criar usuário, livros, convites, membros. A do modo client é `infrastructure/http/client/remote_access_facade.zig`. Escrita devolve `?Refusal`; erro de armazenamento vira `storage.unavailable`, ou `storage.unclaimed` sem a trava do banco (logado), lista que falha sobe como erro. A local chama o `AccessUseCase`; `Claim` opcional (no standalone, `startup.Holder`). |

O Plano de contas, o Extrato e o Lançar não têm facade: leem e gravam no `Book` (`shell/actions.zig`, `screens/entry_writes.zig`),
que guarda pela porta `ports/ledger_store.zig` (`FinanceLedger` no standalone, `RemoteLedgerStore` no client).

- Execução real: exportar `DRACMA_DB_PASSWORD` e `dracma standalone` (config em `application.yaml`, banco `dracma` em localhost). Os dados são reais: não imprimir nomes nem valores nos logs.
