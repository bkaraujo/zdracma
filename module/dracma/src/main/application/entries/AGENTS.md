# application/entries

**API pública.** `application/entries.zig`, com o namespace `entries.drawer`. Os arquivos de `entries/` são privados (regra `layer`). Só lê o livro; os resultados vivem no `scratch`.

- `EntriesUseCase` (`use_case/`): o que as telas de lançamentos mostram, pronto para o cliente: Extrato do mês, Parcelamentos com faturas e meses à frente, contas para escolher; e o Lançar traduzido no `CreateSpec` (`launched`).
- `entries.drawer` (`drawer/`): o painel do lançamento: o que ele mostra, pronto para o cliente, o Salvar traduzido no `UpdateSpec` (`edited`), e o Estornar e o desfazer no `ReverseSpec` (`reversing`, `undoing`), que o painel do desktop também usa.
- As funções `*Part` e `drawer.part` dizem o que a tela lê do livro (`application/ledger.zig: Part`), as mesmas para as rotas do `server` e para o `standalone`.
