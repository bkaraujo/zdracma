# domain/importing

**Papel.** Contexto da importação de extratos e faturas: documento lido, revisão contra a conta, regras de prefixo (`rule.zig` decide o que uma pode ter: descrição, categoria e anotação; as do livro são `ledger.rules`), duplicatas, histórico, estornos/créditos e a confirmação que escreve as linhas (`confirm.zig`, tudo ou nada).

**Restrições.** Puro: não lê arquivo nem PDF (isso é `infrastructure/importing/`); recebe o `document.zig` já lido. Sem UI/HTTP/persistência.

**Duplicatas.** `duplicates.seen` olha do primeiro ao último dia entre o período do documento e as suas linhas: a fatura traz a compra parcelada com o dia da compra, antes do ciclo.

**Nome longo (observado).** `document.clean` compõe o nome do banco e o corta em 80 caracteres na revisão, antes de comparar duplicatas e gravar: um nome longo não recusa o lote.

**Histórico (observado).** `history.Index` ordena os lançamentos e os separa pela chave do nome uma vez por documento, não por linha.

**Encaixe na arquitetura.** Decide o que a importação grava; o `infrastructure/importing/reader.zig` produz o documento e a tela `screens/form/importing*.zig` mostra a revisão.

**Totais.** `totals.zig` soma as linhas que vão entrar e conta as que já estão no livro.
