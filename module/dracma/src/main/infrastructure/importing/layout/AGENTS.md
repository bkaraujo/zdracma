# infrastructure/importing/layout

**Papel.** Um arquivo por formato de extrato/fatura: BTG (conta e fatura), Santander (conta, consolidado e fatura), Sicoob, Flash (CSV). Cada um reconhece o documento e extrai as linhas.

**Restrições.** Cada layout é independente; um novo formato é um arquivo novo registrado no `reader.zig`, com fixture em `src/test/fixtures/`. Sem regra de negócio.

**Encaixe na arquitetura.** Alimenta `../reader.zig`; o resultado é um `domain/importing/document.zig`.
