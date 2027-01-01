# application/importing

**API pública.** `application/importing.zig`, com o namespace `importing.review`. Os arquivos de `importing/` são privados (regra `layer`). Só lê o livro; gravar é do `ledger.ChangeUseCase`.

- `ImportingUseCase` (`prefixes.zig`): os prefixos da importação, em ordem, com a busca, para a web e o desktop.
- `importing.review` (`review/`): a revisão da Importação: as linhas do documento contra a conta, com a categoria e a descrição sugeridas ou escolhidas, quantas vão, o total, as sem categoria e por que o Importar ainda não pode; e a fila de conflitos com o motivo de cada um.
