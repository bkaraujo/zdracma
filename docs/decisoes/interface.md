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
| 16/12/2026 | Alt+←/→ muda o período e Alt+↑/↓ a tela; Extrato e Parcelamentos no mesmo mês. Menu em grupos sanfona; tema claro, escuro ou sistema. |
| 16/12/2026 | Orçamento editado na própria célula, como numa planilha. |
| 16/12/2026 | Na Evolução, o valor clicado abre os lançamentos num painel, com o caminho completo da conta. |
| 20/12/2026 | Copiar realizado e Limpar pedem confirmação. |
| 21/12/2026 | Mensagem de erro nunca redimensiona o leiaute. |
| 28/12/2026 | A web não tem endereço por tela nem voltar, como a nativa (31 diferenças alinhadas, PR #73). |
| 28/12/2026 | Configuração ganha aceleração do scroll e tamanho das fontes; a tela Componentes sai. |

## Pedidas, ainda fora do `master` (28/12/2026)

- Patrimônio, Evolução e Orçamento com a lista de contas recolhível, como no Plano de contas, abrindo fechada até o 2º nível.
- Sem as bolinhas de cor ao lado das contas: não há cadastro dessa informação.
- Abrir um nível da lista não redimensiona a tela.
