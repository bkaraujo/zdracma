# Plano de contas

Árvore com 5 raízes fixas (ativo, passivo, patrimônio, receita, despesa). Conta financeira não tem subcontas. Conta inativa não recebe lançamento novo. Excluir conta com lançamentos pede a conta de destino.

No máximo 3 níveis, contando a raiz (limite `account.depth`, 2 abaixo dela): criar ou mover para o 4º é recusado, e a conta do 3º nível não tem o "+". Conta gravada mais fundo antes do limite continua lida, pode ser renomeada no grupo em que está ou trazida para cima.

A tela não mostra saldos. Os grupos do segundo nível começam fechados; o clique na linha abre e fecha; ao sair da tela isso é esquecido. O diálogo de excluir sempre mostra o campo da conta de destino.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

No `server`, os saldos vêm do resumo por conta e mês (`finance.account_month`), mais as transações do mês até o dia pedido.

## Código

- `module/dracma/src/main/domain/ledger/chart.zig`
- `module/dracma/src/main/domain/ledger/chart_edit.zig`
- `module/dracma/src/main/domain/ledger/removal.zig`
- `module/dracma/src/main/infrastructure/ui/screens/chart.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/chart.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
