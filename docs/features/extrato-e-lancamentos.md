# Extrato e lançamentos

Partidas dobradas: 2 ou mais pernas, entra = sai. O extrato mostra as contas com extrato por mês ou ano, com saldo inicial, pendente e final.

- Estorno e reembolso saem da compra original e não passam do valor dela.
- Mês fechado recusa criar, alterar ou remover o que tem data efetiva até o fim dele.

## Código

- `module/dracma/src/main/domain/ledger/`
- `module/dracma/src/main/application/usecases/entries_use_case.zig`
- `module/dracma/src/main/application/usecases/change_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/statement.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/statement.js`
