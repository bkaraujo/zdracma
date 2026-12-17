# infrastructure/ui/screens/form

**Papel.** A tela que cada opção do menu abre, uma por arquivo: Início (`start`), Extrato (`statement`), Parcelamentos (`installments`), Orçamento (`budget`), Projetos (`projects`), Importação (`importing`), Evolução (`evolution`), Patrimônio (`net_worth`), Conflitos (`conflicts`), Configuração (`preferences`), Sobre (`about`) e Componentes (`gallery`). Também as partes de uma tela: `project_view` (Projetos), `importing_review` (Importação), `memory` (painel Memória de cálculo de Evolução e Patrimônio) e `finances` (aba de Componentes).

**Restrições.** Seguem o protótipo aprovado: a navegação e os identificadores `navigation_test`/`drivers_test` não mudam sem o protótipo mudar. Sem regra de negócio: o domínio decide via `actions`/facade. O que aparece por cima da tela vai em `../dialog/`.

**Encaixe na arquitetura.** Corpo das telas desenhadas por `screens.zig`, sobre `widgets/` e `toolkit/`. Ainda fora do lugar: o Plano de contas está em `../chart.zig` e `account_form.zig` (diálogo dele) está aqui.
