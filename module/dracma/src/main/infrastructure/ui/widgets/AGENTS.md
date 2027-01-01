# infrastructure/ui/widgets

**API pública.** `ui/widgets.zig`, um namespace por componente (`widgets.button`, `widgets.toast`, ...). Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Componentes reutilizáveis sobre o toolkit: botão, campo, editor, dropdown, tabela, lista, abas, cartão, badge, toast, diálogo, rolagem (`scroller.zig`: parte cujo conteúdo sobe e desce com a roda; o deslocamento fica com quem chama; `shrinking`: parte de uma coluna que só rola quando a coluna não cabe, e guarda sozinha onde está), data, dinheiro, gráficos, grade, ícones, menu lateral. O toast (`toast.zig`) tem um "×" só do ponteiro: não recebe foco, para não tirar o teclado da tela.

**Restrições.** Sem regra de negócio nem conhecimento de tela; não importa `platform` nem `gfx/cpu`. Cada widget devolve o que o usuário fez (clique, texto, escolha).

**Textos.** Nenhum texto visível no código (regra do dono, 25/12/2026): vem de `resources/*.properties` por `domain/shared/messages.zig`, chaves `widgets.*`.

A grade (`grid.zig`) monta só as linhas que estão à vista, mais uma, e põe um espaço no lugar das linhas de cima. No primeiro quadro, quando ainda não tem tamanho, monta todas (pedido do dono de desempenho, 23/12/2026).

O cartão do diálogo (`dialog.zig`) nunca passa da altura da janela: o que vem entre `begin` e `foot` rola quando não cabe, e o título, a linha do erro e os botões ficam à vista. Todo diálogo chama `foot` antes de `said`/`actions`. A lista de dentro fica com a roda sobre ela, e o Tab traz à vista a parte para onde foi.

As colunas da tabela (`table.zig`) têm largura fixa em pixels lógicos; o leiaute recebe `Column.size(ui)`, já na escala da janela, também onde a tela desenha a própria célula.

O texto do campo (`field.zig`) é copiado para o quadro ao ser pintado: o leiaute só acontece no fim, e a tela pode ter liberado o `Editor` até lá.

Atalhos do campo por palavra (pedido do dono, 29/12/2026): Ctrl+←/→ pula palavra (com Shift seleciona) e Ctrl+Backspace/Delete apaga palavra. Palavra é letra, dígito, `_` ou qualquer caractere fora do ASCII. Campo secreto conta como uma palavra só, para não mostrar onde ficam os espaços.

**Encaixe na arquitetura.** Vocabulário visual de `screens/`. `budget.zig` hoje só é usado pelos testes (a tela Componentes, que o mostrava, saiu em 28/12/2026).

O dropdown (`dropdown.zig`) mostra a barra de rolagem quando há mais opções do que cabem, e só rola sozinho quando o cursor do teclado anda: a roda e a barra ficam onde foram deixadas. Com `Offer.levels` as opções são uma árvore (pedido do dono, 29/12/2026): o filtro mantém os grupos acima do que achou, e a opção sem `pickable` só aparece, apagada. Na web é o `Combo` com `levels` (`web/components.js`).

As grades de Patrimônio, Evolução e Orçamento são árvores (pedido do dono, 28/12/2026): `folding.zig` guarda o que está fechado (os grupos logo abaixo das raízes começam fechados, como no Plano de contas) e tira das linhas o que está escondido; `grid.zig` desenha o +/− e diz em `Spec.toggled` o grupo clicado. Na web é o mesmo em `Screens.folding` (`web/components.js`).
