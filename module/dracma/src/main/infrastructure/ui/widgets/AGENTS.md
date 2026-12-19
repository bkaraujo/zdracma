# infrastructure/ui/widgets

**Papel.** Componentes reutilizáveis sobre o toolkit: botão, campo, editor, dropdown, tabela, lista, abas, cartão, badge, toast, diálogo, rolagem (`scroller.zig`: parte cujo conteúdo sobe e desce com a roda; o deslocamento fica com quem chama), data, dinheiro, gráficos, grade, ícones, menu lateral.

**Restrições.** Sem regra de negócio nem conhecimento de tela; não importa `platform` nem `gfx/cpu`. Cada widget devolve o que o usuário fez (clique, texto, escolha).

**Encaixe na arquitetura.** Vocabulário visual de `screens/`. Aparecem na tela Componentes (`screens/form/gallery.zig`).
