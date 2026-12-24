# infrastructure/ui/widgets

**Papel.** Componentes reutilizáveis sobre o toolkit: botão, campo, editor, dropdown, tabela, lista, abas, cartão, badge, toast, diálogo, rolagem (`scroller.zig`: parte cujo conteúdo sobe e desce com a roda; o deslocamento fica com quem chama), data, dinheiro, gráficos, grade, ícones, menu lateral.

**Restrições.** Sem regra de negócio nem conhecimento de tela; não importa `platform` nem `gfx/cpu`. Cada widget devolve o que o usuário fez (clique, texto, escolha).

A grade (`grid.zig`) monta só as linhas que estão à vista, mais uma, e põe um espaço no lugar das linhas de cima. No primeiro quadro, quando ainda não tem tamanho, monta todas (pedido do dono de desempenho, 23/12/2026).

As colunas da tabela (`table.zig`) têm largura fixa em pixels lógicos; o leiaute recebe `Column.size(ui)`, já na escala da janela, também onde a tela desenha a própria célula.

O texto do campo (`field.zig`) é copiado para o quadro ao ser pintado: o leiaute só acontece no fim, e a tela pode ter liberado o `Editor` até lá.

**Encaixe na arquitetura.** Vocabulário visual de `screens/`. Aparecem na tela Componentes (`screens/form/gallery.zig`).
