# Interface

Os condutores em vigor estão em [`LEIAUTE.md`](../LEIAUTE.md).

## Protótipo

| Data | Decisão |
|---|---|
| 15/12/2026 | O protótipo aprovado é a fonte da verdade: muda primeiro ele, depois o código. |
| 15/12/2026 | Condutores de interface testados em código. "Testes de navegação jamais devem ser alterados após o protótipo ser aprovado." |
| 15/12/2026 | Telas do Java e do protótipo em Rust/GTK4 são só referência. |
| 28/12/2026 | Entre as versões, a nativa é a referência; a web copia medidas, textos e posições. |

## Comportamento

| Data | Decisão |
|---|---|
| 15/12/2026 | Todo dropdown filtra ao vivo. |
| 15/12/2026 | Toda ação mostra um toast; posição, tempo e quantidade são configuráveis. |
| 15/12/2026 | O cabeçalho de cada tela tem só o nome do item de menu. |
| 15/12/2026 | Na Evolução, só a tabela, sem gráfico de barras; clicar num valor mostra a memória de cálculo. No Patrimônio, painel "Composição do ativo". No Plano de contas, ícones de +, lápis, cadeado e lixeira vermelha. |
| 16/12/2026 | A janela abre centralizada, em metade do monitor até Full HD e em 1920×1080 acima disso; no Wayland a posição é do compositor (PR #16). Duplo clique no título maximiza. |
| 16/12/2026 | A repetição de tecla começa no mínimo 200 ms depois de apertada (PR #14). |
| 16/12/2026 | Conta nova: tipo e conta-pai em dropdowns com filtro (PR #20). Logo do Java (`coin.png`). |
| 16/12/2026 | Alt+←/→ muda o período e Alt+↑/↓ a tela; Extrato e Parcelamentos no mesmo mês. Menu em grupos sanfona; tema claro, escuro ou sistema. |
| 16/12/2026 | Orçamento editado na própria célula, como numa planilha. |
| 16/12/2026 | Na Evolução, o valor clicado abre os lançamentos num painel, com o caminho completo da conta e barra de rolagem visível, "como é feito na tela de patrimônio" (PR #22). |
| 20/12/2026 | Copiar realizado e Limpar pedem confirmação. |
| 21/12/2026 | Mensagem de erro nunca redimensiona o leiaute: linha reservada, aviso ou faixa no alto. |
| 25/12/2026 | No `client`, a tela mostra "Carregando…" enquanto o relatório não chega. |
| 28/12/2026 | Patrimônio, Evolução e Orçamento com a lista de contas recolhível, como no Plano de contas, abrindo fechada até o 2º nível; abrir um nível não redimensiona a tela (PR #75). |
| 28/12/2026 | Sem as bolinhas de cor ao lado das contas: não há cadastro dessa informação (PR #75). |
| 28/12/2026 | Web e nativa: o Lançar do desktop segue o da web, mantido o campo Parcelas; a gaveta do desktop vai para a web; o botão de dados de exemplo sai (PR #73). |
| 28/12/2026 | Cores e tamanhos das duas interfaces num só `theme.css` (PR #74). |
| 28/12/2026 | A web não tem endereço por tela nem voltar, como a nativa (31 diferenças alinhadas, PR #73). |
| 28/12/2026 | Configuração ganha aceleração do scroll e tamanho das fontes; a tela Componentes sai. |
| 29/12/2026 | Sobre sai do menu e vira uma aba de Configuração (abas Geral e Sobre), nos três modos; o protótipo passa a mostrar os menus do app (Conflitos e Administração). Protótipo aprovado no mesmo dia. |
| 29/12/2026 | No menu, Configuração e Sair viram ícones na linha do tema, no rodapé. Pedido do dono; protótipo aprovado no mesmo dia. |
| 29/12/2026 | "Certifique-se que o processo de build completo faz a verificação de igualdade entre as telas": o job `web` do CI compara os textos de cada tela na web e na nativa e falha quando diferem (`module/dracma/src/test/screens_match.zig`). As diferenças que já existiam ficam declaradas ali (Plano de contas e Sobre), sem mudar as telas. |
| 29/12/2026 | Clicar numa transação, em qualquer tela, abre a mesma gaveta do Extrato: "Esse deve ser o comportamento padrão". Vale para Extrato, Parcelamentos, Evolução e Patrimônio; Conflitos e Importação não listam lançamentos do livro. Protótipo aprovado no mesmo dia. |
| 29/12/2026 | Na gaveta do lançamento e no Lançar, a lista de contas mostra todas, nos dois lados, com barra de rolagem; o filtro ao vivo mantém os grupos acima do que achou, e só se escolhe conta do 3º nível ("Exatamente o 3º"). No Plano de contas, conta do 3º nível não tem o "+". |
| 29/12/2026 | A situação do lançamento é um selo com ícone (✓ verde para Realizado, relógio âmbar para Planejado), padrão em toda tela, no lugar da caixa de marcar; editando, as duas lado a lado. As demais caixas trocam o quadradinho pelo ✓. Aprovado numa página de proposta, que o dono aceitou no lugar do protótipo ("a proposta basta"). Regra em [`LEIAUTE.md`](../LEIAUTE.md), seção 5. |
| 29/12/2026 | O aviso (toast) tem no rodapé uma linha que encolhe e marca o tempo que ele ainda fica visível, na nativa e na web. Pedido do dono, com imagem de referência. |
| 30/12/2026 | A Administração ganha abas, Saúde (o que ela mostra hoje) e Manutenção, com Recalcular totalizadores: confirmação e, depois, livros conferidos, somas corrigidas e duração. Aprovado numa página de proposta. |
| 30/12/2026 | As preferências da Configuração e o tema ficam com o usuário, em `app.user_preference`, e não mais só no aparelho ou no navegador, que guardam uma cópia. |
| 31/12/2026 | A Importação ganha as abas Importar e Prefixos; o menu não muda. Prefixos lista, cria, edita e exclui; na revisão a anotação do prefixo e a origem da categoria aparecem sob os campos. Pedido do dono; protótipo aprovado no mesmo dia. |
