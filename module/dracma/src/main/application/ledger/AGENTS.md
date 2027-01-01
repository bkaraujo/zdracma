# application/ledger

**API pública.** `application/ledger.zig`. Os arquivos de `ledger/` são privados (regra `layer`).

**Caso de uso.** `ChangeUseCase` (`change/`): as mudanças que as telas pedem ao livro: conta, lançamento, estorno, orçamento, projeto, grupo, item, importação, prefixo, fila de conflitos (descartar só tira da fila, o lançamento original fica), fechamento. Decide pelo domínio e grava pela porta `LedgerBook`, e devolve a recusa que a tela mostra como está, pois a tela é burra; a mudança que a porta não guardou volta do mesmo jeito, nunca como sucesso.

**Portas de saída.**
- `LedgerBook` (`book.zig`): o livro em que uma mudança é decidida e gravada. `replica` como está; `write` grava e aplica os eventos, e devolve a `Refusal` quando o armazenamento não guardou, com o livro como estava. O `Book` da UI é o adaptador.
- `LedgerStore` (`store.zig`): onde o livro escolhido é guardado. `load` devolve a `Replica`, `persist` guarda o que os eventos de uma mudança tocaram; `Denied` quando o papel não grava, `Changed` quando outro alterou o livro, `Expired` quando a sessão terminou no servidor, `Unreachable` quando ele não responde, `Unclaimed` quando a trava do banco se perdeu.
- `SharedLedger` (`shared/`): o livro compartilhado no servidor, com versão. `load` devolve `Replica` e versão; `loadPart`, só o que uma tela mostra (`Part`: as contas, o mês fechado, os totais dos meses dela, os lançamentos que ela lista e as regras da importação), para ler e nunca gravar; `keep` grava só na versão lida, senão `Conflict`.
- `LedgerParts` (`parts.zig`): o que uma tela do `standalone` lê do livro (`Part`), nunca o livro inteiro; o adaptador é o `FinanceLedger.parts`.
