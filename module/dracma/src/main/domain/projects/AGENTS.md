# domain/projects

**Papel.** Projetos e grupos, itens esperados por conta de despesa, vínculo item↔perna de transação, relatório previsto × usado.

**Restrições.** Puro; as regras só decidem e quem chama escreve no `store.zig`.

**Encaixe na arquitetura.** Contexto próprio do `domain`; hoje consumido pela UI de Projetos por `infrastructure/ui/shell/actions.zig` (`application/usecases/projects_use_case.zig` ainda vazio).
