# application/usecases

**Papel.** Casos de uso por bounded context, um arquivo por contexto: `ledger_use_case` (plano de contas, fechamento), `budget_use_case`, `reporting_use_case`, `preferences_use_case`, `access_use_case` (entrar e sair, criar usuário, livros, convites, membros, renomear e apagar livro, e na primeira entrada a importação do Java (`importLegacy`, livro "Dracma Java"): confere o formulário no `domain/access` e traduz as recusas da porta em `Refusal` com chave `access.*`); `replication_use_case` (no servidor, `change` carimba como eventos do servidor o que uma mudança do client fez e aplica no livro lido; recusa mudança vazia, `ledger_created` e `transaction_held`); `projects` e `importing` ainda são marcadores. Cada caso orquestra: carrega pela porta, aplica a regra do `domain`, grava pela porta.

**Restrições.** Sem regra de negócio própria (ela é do `domain`) e sem conhecer `infrastructure`, UI ou HTTP. Recusa de regra volta como `?Refusal`/`Outcome`; erro de armazenamento sobe como erro. Importa `domain`, `commons` e `../ports/`.

**Encaixe na arquitetura.** Meio da cadeia UI → Facade → **UseCase** → BusinessService → DomainObject. Chamado pelas facades (`infrastructure/ui/screens/facade/`) e pelas rotas do `server` (`infrastructure/http/server/`), que fazem o caso de uso por requisição com o `actor` do filtro.
