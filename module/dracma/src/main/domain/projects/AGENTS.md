# domain/projects

**Papel.** Projetos e grupos, itens esperados por conta de despesa, vínculo item↔perna de transação, relatório previsto × usado.

**Restrições.** Puro; as regras só decidem e quem chama escreve no `store.zig`.

O relatório (`report.zig`) passa uma vez só pelas transações e preenche itens, grupos e contagem juntos. Antes, cada item, cada grupo e a contagem liam todas as transações. Quem desenha a cada quadro guarda o resultado (pedido do dono de desempenho, 23/12/2026).

Projeto arquivado não aparece na lista de projetos da gaveta do lançamento, e nada do que o toca muda (`Projects.touchesArchived`, conferido em `ledger/update`, `reversal`, `create.delete` e `removal`).

**Encaixe na arquitetura.** Contexto próprio do `domain`; hoje consumido pela UI de Projetos por `infrastructure/ui/shell/actions.zig` (`application/usecases/projects_use_case.zig` ainda vazio).

**Somas.** O que as telas mostram somado ou subtraído de um projeto sai de `report.zig` (`Report.summary`, `Report.used`, `balance`).
