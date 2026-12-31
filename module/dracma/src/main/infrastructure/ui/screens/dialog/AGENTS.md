# infrastructure/ui/screens/dialog

**Papel.** O que aparece por cima da tela aberta pelo menu (`dialog.begin/end`): gaveta do extrato (`statement_drawer`: entra pela direita em 260 ms e sai em 200 ms; `Statement.wake` pede os quadros da animação; Parcelamentos, Evolução e Patrimônio abrem a mesma, os dois últimos por `memory.Listed`), a edição do lançamento dentro dela (`entry_edit`: título, situação, anotação e pernas), exclusão de lançamento (`entry_removal`), lançamento novo (`entry_form`; o id nasce ao abrir, para o Salvar repetido depois de uma resposta perdida não duplicar), projeto (`project_form`), exclusão de conta (`account_removal`), escolha do arquivo a importar (`file_pick`), exclusão de prefixo da importação (`prefix_removal`), Copiar realizado e Limpar do Orçamento (`budget_write`) e as confirmações `conflict_discard` e `project_archive`.

**Restrições.** Descritos por último, na raiz do quadro (`overlays`), sobre a tela; nunca guardam ponteiros do quadro anterior nem do livro (ele pode ser relido com o diálogo aberto): guardam o `Id`, buscado de novo a cada quadro, ou cópia própria (a anotação de uma perna fica no `memo` da `Row`). Os que editam o livro gravam por `actions`/facade e devolvem se algo mudou; as confirmações só devolvem a escolha, e a tela grava. A chave de `ui.open` não muda ao mover um diálogo (as imagens de referência dependem dela).

Entre os campos e o pé, chame `dialog.foot`: numa janela baixa os campos rolam e o pé (erro e botões) fica à vista.

As contas de `entry_form` e `entry_edit` são a árvore toda (`Offer.levels`); só as do 3º nível (`Chart.pickable`) podem ser escolhidas.

Esc fecha primeiro o que está mais em cima: antes de `dialog.begin`, chame `dismiss` do dropdown e do calendário que o diálogo abre. Na edição, uma linha fica no ano em que começou (`Row.year`), mesmo que o dia dela mude de ano.

**Encaixe na arquitetura.** Parte de `screens/`; cada diálogo pertence a uma tela de `../form/` (ou a `../chart.zig`) e é aberto por ela.
