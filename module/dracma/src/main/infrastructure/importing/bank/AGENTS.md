# infrastructure/importing/bank

**Papel.** Utilitários comuns aos layouts: valores como os bancos escrevem (`amount.zig`, `1.234,56`, `R$`, `D`/`-`), textos e dias (`texts.zig`) e o que as faturas de cartão compartilham (`invoice.zig`).

**Restrições.** Funções puras sobre texto; sem E/S.

**Encaixe na arquitetura.** Usado por `../layout/*`.
