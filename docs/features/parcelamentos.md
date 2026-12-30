# Parcelamentos

Compras de 2 a 999 parcelas, lançadas pelo campo Parcelas do Lançar do desktop (a web não o tem). A sobra da divisão vai na primeira. O vencimento é a data da compra mais os meses da parcela.

A tela mostra o total do mês, o que falta pagar depois dele, as parcelas dos meses à frente e as compras do mês (conta, parcela, valor do mês e restante). Uma compra abre o painel do lançamento.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

No `server`, a tela lê do resumo por conta e mês (`finance.account_month`) o total dos meses à frente, e das transações só as compras com parcela no mês, das quais sai o restante.

## Código

- `module/dracma/src/main/domain/ledger/installments.zig`
- `module/dracma/src/main/domain/ledger/installment_plan.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/installments.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/installments.js`
- `module/dracma/src/web/entry.js` (o painel que uma compra abre)
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
