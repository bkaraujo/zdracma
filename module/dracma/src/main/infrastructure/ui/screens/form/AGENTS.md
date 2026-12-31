# infrastructure/ui/screens/form

**Papel.** A tela que cada opção do menu abre, uma por arquivo: Início (`start`), Extrato (`statement`), Parcelamentos (`installments`), Orçamento (`budget`), Projetos (`projects`), Importação (`importing`), Evolução (`evolution`), Patrimônio (`net_worth`), Conflitos (`conflicts`) e Configuração (`preferences`), de que Sobre (`about`) é uma aba. Também as partes de uma tela: `project_view` (Projetos), `importing_review`, `prefixes` e o diálogo `prefix_form` (Importação) e `memory` (painel Memória de cálculo de Evolução e Patrimônio).

Toda lista de transações abre no clique a gaveta do Extrato (pedido do dono, 29/12/2026): tela nova que liste transações faz o mesmo (nos painéis, `memory.Listed`; `screens.zig` chama `overlays` e `wake`).

Numa janela baixa, a lateral de Projetos não passa da tela: os grupos, os projetos soltos e os arquivados rolam sob a busca.

**Restrições.** Seguem o protótipo aprovado: a navegação e os identificadores `navigation_test`/`drivers_test` não mudam sem o protótipo mudar. Sem regra de negócio: o domínio decide via `actions`/facade. O que aparece por cima da tela vai em `../dialog/`.

**Desempenho** (pedido do dono, 23/12/2026, depois de medir lentidão no log). Cada evento que muda algo desenha um quadro (movimento do mouse sobre a mesma parte não), e cada ação monta a tela duas vezes. Por isso, relatório que lê o livro inteiro não é refeito a cada quadro:
- Início, Evolução, Patrimônio, Orçamento (e os valores abertos no painel), Extrato, Parcelamentos, Plano de contas, Projetos e a gaveta do lançamento guardam o relatório em `reported.zig` (`Reported`, numa arena própria). Ele é refeito só quando muda o livro lido ou a sua `version` (`Book.stamp`) ou o que é pedido (ano, período, dia, valor, contas marcadas, projeto, lançamento). A busca de Extrato, Parcelamentos, Plano de contas e Projetos filtra na tela o que veio, sem pedir de novo. No `client`, com o mesmo pedido do mesmo livro, o relatório que havia fica na tela até o novo chegar: gravar nunca mostra "Carregando". O `standalone` pergunta do mesmo jeito (`LocalReportFacade`), mas depois de gravar recalcula sobre o livro em memória, sem reler (`kept_here`).
- No modo `client` o `Reported` não calcula: pede ao servidor pela `ReportFacade`, na fila de leitura, e também pede de novo a cada abertura da tela. Sem relatório ainda, a tela mostra "Carregando…" (ou que não foi possível carregar, com o motivo em aviso); a resposta antiga do mesmo pedido fica até a nova chegar.
- Projetos guarda o relatório de cada projeto até o `Book.stamp` mudar (`Reports` em `projects.zig`) e ordena os projetos uma vez por quadro.
- Com `context.timed`, Evolução, Patrimônio e Orçamento traçam o tempo de cada etapa.

**Encaixe na arquitetura.** Corpo das telas desenhadas por `screens.zig`, sobre `widgets/` e `toolkit/`. Ainda fora do lugar: o Plano de contas está em `../chart.zig` e `account_form.zig` (diálogo dele) está aqui.
