# application/reporting

**API pública.** `application/reporting.zig`, com os namespaces `reporting.overview` e `reporting.worth`. Os arquivos de `reporting/` são privados (regra `layer`). Só lê o livro; os resultados vivem no `scratch`.

- `reporting.overview` (`overview/`): Início, entradas e saídas das contas de dinheiro por mês; Evolução, Receitas, contas logo abaixo de Despesas e Resultado por mês, com total, média, % da receita e cor contra a média, e os lançamentos de um valor; com `all`, todas as contas na ordem da árvore, como o desktop lista.
- `reporting.worth` (`worth/`): Patrimônio, saldos por mês com dívida negativa, figuras do último mês passado, composição do ativo e memória de cálculo, com `plain` no formato do desktop.
- `ReportingUseCase` (`use_case.zig`): os relatórios do domínio como são; só os testes o usam (observado).
