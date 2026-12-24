# domain/importing

**Papel.** Contexto da importação de extratos e faturas: documento lido, revisão contra a conta, regras de categoria, duplicatas, histórico, estornos/créditos e a confirmação que escreve as linhas (`confirm.zig`, tudo ou nada).

**Restrições.** Puro: não lê arquivo nem PDF (isso é `infrastructure/importing/`); recebe o `document.zig` já lido. Sem UI/HTTP/persistência.

**Duplicatas.** `duplicates.seen` olha do primeiro ao último dia entre o período do documento e as suas linhas: a fatura traz a compra parcelada com o dia da compra, antes do ciclo.

**Encaixe na arquitetura.** Decide o que a importação grava; o `infrastructure/importing/reader.zig` produz o documento e a tela `screens/form/importing*.zig` mostra a revisão.
