# domain/access

**Papel.** Quem usa o app e em que livro: papéis (`Dono`, `Editor`, `Leitor`), o que as telas Entrar, Escolher livro e Livro e membros mostram (livros, membros, convites) e o que um formulário confere antes de ir ao banco (login, senha, nome do livro, papel do convite).

**Restrições.** Puro, como todo o `domain/`: não fala com banco. Quem vê e grava o quê é decidido no PostgreSQL (RLS e funções de `finance`, ver `infrastructure/persistence/schema/`); aqui só se recusa o que nem precisa ir ao banco.

**Encaixe na arquitetura.** Usado por `application/usecases/access_use_case.zig` e pelas telas de acesso.
