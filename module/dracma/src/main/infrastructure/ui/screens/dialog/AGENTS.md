# infrastructure/ui/screens/dialog

**Papel.** O que aparece por cima da tela aberta pelo menu (`dialog.begin/end`): gaveta do extrato (`statement_drawer`), lançamento (`entry_form`), projeto (`project_form`), exclusão de conta (`account_removal`), linha de importação (`importing_line`) e as confirmações `conflict_discard`, `project_archive` e `gallery_confirm`.

**Restrições.** Descritos por último, na raiz do quadro (`overlays`), sobre a tela; nunca guardam ponteiros do quadro anterior. Os que editam o livro gravam por `actions`/facade e devolvem se algo mudou; as confirmações só devolvem a escolha, e a tela grava. A chave de `ui.open` não muda ao mover um diálogo (as imagens de referência dependem dela).

**Encaixe na arquitetura.** Parte de `screens/`; cada diálogo pertence a uma tela de `../form/` (ou a `../chart.zig`) e é aberto por ela.
