# application/replication

**API pública.** `application/replication.zig`, com uma função: `change` (no servidor, a mudança que um client mandou). O arquivo de `replication/` é privado (regra `layer`).

Confere cada payload pelas regras do domínio (`replication.validation`), carimba como eventos do servidor o que a mudança do client fez e aplica no livro lido. O que conferir e aplicar um payload gasta é devolvido antes do seguinte, numa arena própria, porque a da requisição só devolve no fim: nada guardado pode apontar para ela, o livro copia o que grava e a recusa sai com os textos copiados (`Refusal.copied`). Recusa mudança vazia, `ledger_created` e `transaction_held`.
