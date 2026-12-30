# Extrato e lançamentos

Partidas dobradas: 2 ou mais pernas, entra = sai. O extrato mostra as contas com extrato por mês ou ano, com saldo inicial, pendente e final.

- Estorno e reembolso saem da compra original e não passam do valor dela.
- Uma linha abre o painel do lançamento (desktop e web): ver, Editar e Salvar, pernas, Estornar, devoluções, Excluir e anotação.
- No painel e no Lançar, a lista de contas é a árvore toda; só conta do 3º nível (raiz › grupo › conta) pode ser escolhida. O que se digita filtra ao vivo e mantém os grupos acima do que achou; achar um grupo mostra o que está nele. A conta de outro nível já gravada num lançamento continua nele enquanto não for trocada.
- Mês fechado recusa criar, alterar ou remover o que tem data efetiva até o fim dele.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha. Salvar, Estornar e Excluir trazem na resposta a tela e a gaveta recalculadas (desktop e web), sem recarregar.

No `server`, o Extrato tira o saldo inicial do resumo por conta e mês (`finance.account_month`) e lê só as transações do mês; o painel do lançamento lê só ele, as contas e os projetos.

## Código

- `module/dracma/src/main/domain/ledger/`
- `module/dracma/src/main/application/usecases/entries_use_case.zig`
- `module/dracma/src/main/application/usecases/change_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/statement.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/statement.js`
- `module/dracma/src/main/application/usecases/drawer_use_case.zig`
- `module/dracma/src/web/entry.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
- `module/dracma/src/main/infrastructure/http/client/screen_views.zig`
- `module/dracma/src/main/infrastructure/http/server/kept_views.zig`
