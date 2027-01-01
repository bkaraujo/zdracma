# application/screens

**API pública.** `application/screens.zig`. Os arquivos de `screens/` são privados (regra `layer`).

- `Request`, `Report` e `answer` (`reports/`): o que as telas do desktop pedem (Início, Evolução, Patrimônio, Orçamento e os valores abertos, Extrato, a gaveta do lançamento, Parcelamentos, Plano de contas e Projetos), respondido pelos casos de uso de cada tela: no `standalone` sobre o livro do aparelho; no `client` as mesmas respostas vêm das rotas do servidor.
- `ScreenReadingUseCase` (`reading.zig`): no `standalone`, lê pela porta `ledger.LedgerParts` a parte que o relatório pede (`partOf`, com as mesmas funções `*Part` que as rotas do `server` usam) e o calcula com `answer`.
- `ReportFacade` (`facade.zig`), porta de entrada do que as telas mostram: `infrastructure/http/client/` a implementa no `client` e `ui/screens/facade/local/` no `standalone`; só o livro do aparelho é calculado pela tela. `kept_here` diz que, depois de uma gravação, a tela é recalculada aqui, sobre o livro em memória (`standalone`). Em `Asked`, `again` diz que a tela já mostra o relatório e só o livro mudou.
