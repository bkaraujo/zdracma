# domain/projects

**Papel.** Projetos e grupos, itens esperados por conta de despesa, vínculo item↔perna de transação, relatório previsto × usado.

**Restrições.** Puro; as regras só decidem e quem chama escreve em `ledger.projects` (`Projects`), onde ficam os projetos, os grupos e os itens do livro. Do `domain`, importa só `shared` e `ledger`.

O relatório (`report.zig`) passa uma vez só pelas transações e preenche itens, grupos e contagem juntos. Antes, cada item, cada grupo e a contagem liam todas as transações. Quem desenha a cada quadro guarda o resultado (pedido do dono de desempenho, 23/12/2026).

Projeto arquivado não aparece na lista de projetos da gaveta do lançamento, e nada do que o toca muda (`Projects.touchesArchived`, conferido em `ledger/update`, `reversal`, `create.delete` e `removal`).

**Encaixe na arquitetura.** Contexto próprio do `domain`; as mudanças passam por `application/ledger/change.zig` e a leitura no servidor por `records_use_case.zig`; a tela Projetos do desktop também lê daqui direto (`ProjectsUseCase` ainda vazio).

**Somas.** O que as telas mostram somado ou subtraído de um projeto sai de `report.zig` (`Report.summary`, `Report.used`, `balance`).
