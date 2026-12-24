# Plano de contas

Árvore com 5 raízes fixas (ativo, passivo, patrimônio, receita, despesa). Conta financeira não tem subcontas. Conta inativa não recebe lançamento novo. Excluir conta com lançamentos pede a conta de destino.

## Código

- `module/dracma/src/main/domain/ledger/chart.zig`
- `module/dracma/src/main/domain/ledger/chart_edit.zig`
- `module/dracma/src/main/domain/ledger/removal.zig`
- `module/dracma/src/main/infrastructure/ui/screens/chart.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/chart.js`
