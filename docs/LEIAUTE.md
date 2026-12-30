# Especificação de leiaute

Os condutores do leiaute do Dracma, no desktop e na web. O protótipo aprovado ("Protótipo Dracma desktop") é a fonte da
verdade: cada condutor aqui descreve o que ele desenha e diz onde o código o testa. Mudar um condutor é decisão do
protótipo: muda primeiro o protótipo, ele é aprovado de novo, e só então o código e o teste.

Entre as versões a referência é a nativa (decisão do dono, 28/12/2026): `client` e `standalone` são o mesmo desenho, e a
web copia as medidas, os textos e a posição deles. Só a suavização das letras muda, que é do navegador.

Medidas em pixels lógicos. Cores, espaços, tamanhos de texto e o quadro da tela ficam num lugar só,
`module/dracma/src/web/theme.css`: a web o liga na página e o desktop o lê na compilação (`toolkit/theme.zig`).
Valem para a fonte padrão (14 px); com outra na Configuração, as da barra lateral e as das telas crescem ou diminuem na
proporção da fonte de cada uma (`display_test.zig`).

## 1. Quadro da tela

| Condutor | Regra | Teste |
|---|---|---|
| Menu lateral | Largura fixa (`layout.sidebar`), altura da janela. No desktop, com janela baixa, as telas rolam entre a marca e o tema. | `drivers_test.zig`: "the frame…", "in a low window the menu…" |
| Barra do título | Altura fixa (`layout.topbar`) no alto do conteúdo. | `drivers_test.zig`: "the frame…" |
| Conteúdo | Ocupa o resto da janela, até a borda direita e a de baixo. | `drivers_test.zig`: "the frame…" |
| Tabelas e cartões de números | Acompanham a largura da janela; os cartões de uma linha têm o mesmo tamanho. | `drivers_test.zig`: "tables and the cards…" |
| Cartões de Escolher livro | Um livro por linha, na mesma largura do cartão Novo livro (pedido do dono, 29/12/2026). | `access_screen_test.zig`; `web.zig`: "Escolher livro…" |
| Janela estreita | A janela abre em metade do monitor (960×540 num Full HD) e nada sai dela: colunas e painéis têm um máximo e um peso (`Size.upto`) e cedem juntos, texto que não cabe é cortado com reticências, e o número de um cartão usa a maior letra que cabe. Na web, os mesmos pesos em `flex`. | `ui_layout_test.zig`: "a child up to a size…"; `widgets_more_test.zig`: "a figure takes…", "a label that yields…" |
| Tela mais alta que a janela | Rola dentro do conteúdo, sem barra; o menu e o título ficam (web: `.content > .screen`). | — |
| Diálogos (desktop) | Nunca mais altos que a janela: o miolo rola; o título, a linha do erro e os botões ficam sempre à vista. Com espaço, o diálogo tem a altura do conteúdo. | `drivers_test.zig`: "a dialog taller than the window…", "Tab brings…" |
| Valores | Dinheiro e percentuais sempre com 2 casas (`1.234,56`, `49,50%`). | `drivers_test.zig`: "money and percents…"; `web.zig`: "values and percentages…" |

## 2. Mensagens de erro

Regra geral: **uma mensagem de erro nunca muda o tamanho nem a posição de outro elemento da tela.** Há três formas, cada
uma para um lugar.

### 2.1 Linha reservada (formulários, diálogos, painéis)

Onde a pessoa digita e grava, o erro aparece numa linha própria, logo acima dos botões da ação.

- A linha existe sempre, vazia enquanto nada foi recusado. Quando um erro aparece ou some, nada se mexe.
- Uma linha só, na cor de erro (`negative` no desktop, `--negative` na web), 12 px, altura de uma linha
  (a de uma linha do texto do corpo: 17 px).
- Texto mais longo que a linha é cortado com reticências. Na web o texto inteiro fica no `title` (aparece ao passar o
  mouse).
- Some (fica vazia) assim que a pessoa muda o que digitou ou a ação dá certo.
- Desktop: `dialogs.said` (`widgets/dialog.zig`), com o texto de `Note.shown` (`widgets/toast.zig`), que esvazia quando a pessoa digita ou escolhe algo. Web: `App.saidLine()` (`app.js`), classe `.said.reserved`; `App.unsaid` esvazia as linhas de uma parte ao digitar ou escolher.

Telas: Entrar, Criar usuário, Novo livro (Escolher livro), Livro e membros (nome, convite, exclusão), todos os diálogos
(lançamento, conta, projeto, grupo, item, exclusões, a senha do modo administrador), Configuração, Importação (passo do arquivo), Orçamento (acima da
grade) e o painel do lançamento no Extrato (acima dos números).

| Teste | O que garante |
|---|---|
| `drivers_test.zig`: "a dialog keeps its size…" | o diálogo não muda de altura nem de posição |
| `drivers_test.zig`: "a form keeps its size…" | o cartão da Importação e o botão Ler arquivo ficam onde estavam |
| `drivers_test.zig`: "Orçamento keeps its grid…" | a grade do Orçamento não desce |
| `access_screen_test.zig` | o cartão de Entrar não muda com "Informe o usuário e a senha." |
| `statement_screen_test.zig` | as linhas do painel do lançamento ficam onde estavam com a recusa do estorno |
| `web.zig`: "leiaute: Entrar, Criar usuário and Novo livro…" | a linha vazia tem 17 px; formulário e botão não se mexem; o `title` traz o texto inteiro |
| `web.zig`: "leiaute: a dialog keeps…" | o diálogo e o botão de confirmar não se mexem |
| `web.zig`: "leiaute: Configuração…" e "leiaute: Orçamento…" | o botão Salvar e a grade não se mexem |

### 2.2 Aviso (recusa fora de formulário)

Quando a tela recusa algo que não vem de um formulário (inativar uma conta raiz no Plano de contas, mudar um projeto
arquivado, um conflito que continua retido, a importação recusada na revisão, um convite que
não espera mais resposta, a leitura da saúde recusada na Administração), a recusa aparece como aviso (toast), na
posição, pelo tempo e na quantidade da Configuração. A tela não abre espaço para ela. O que se repete sozinho (a
Administração lê a saúde a cada poucos segundos) avisa uma vez, até a recusa mudar.

- Desktop: `Context.warn` (`screens/context.zig`). Web: `Toast.show`.
- Teste: `drivers_test.zig`: "a screen keeps its layout when it refuses outside a form…"; `chart_screen_test.zig`,
  `shell_test.zig` e `admin_screen_test.zig` (o texto vai para o aviso, nenhuma linha aparece na tela; na Administração,
  um aviso só enquanto a recusa é a mesma).

### 2.3 Aviso da tela inteira (servidor fora do ar, banco em uso)

Em Entrar e Criar usuário, "Servidor fora do ar" e "Outro Dracma está usando este banco" flutuam no alto da janela,
centralizados, na largura da coluna (400 px), por cima de tudo. A coluna do logo e do formulário fica no meio da janela,
onde estava sem o aviso.

- Desktop: camada `warnings` em `screens/access/entry.zig`. Web: `.warning-panel.floating` (`app.css`).
- Teste: `access_offline_test.zig` (o aviso acaba acima da coluna e o formulário fica onde estava);
  `web.zig`: "leiaute: the server out of reach floats…" (posição `fixed`, logo e formulário parados).

### 2.4 Falha ao abrir a tela

Quando os dados de uma tela não chegam (servidor fora, banco indisponível), o corpo da tela mostra só a mensagem no
lugar do conteúdo. Não é um erro que aparece sobre uma tela já desenhada, então não há o que mover.

## 3. Avisos (toasts)

- Toda ação feita mostra um aviso; posição, tempo e quantidade vêm da Configuração.
- Uma linha no rodapé do aviso (3 px, cor de destaque) encolhe para a esquerda e marca o tempo que ele ainda fica
  visível (pedido do dono, 29/12/2026). Fica por cima do cartão, entre os cantos, e não muda o tamanho dele.
- Os avisos ficam por cima de tudo, inclusive de um diálogo aberto, e não recebem foco nem cliques (o × da web é a
  exceção: fecha o aviso).
- Teste: `drivers_test.zig`: "the notices show over a dialog…"; `toast_test.zig`: "the line of a notice…"; `web.zig`:
  "the toast…" e "Configuração…".

## 4. Abrir e fechar um nível de uma lista

Regra geral (pedido do dono, 28/12/2026): **abrir ou fechar um nível de uma lista nunca muda o tamanho nem a posição de
outro elemento da tela.** Cartões, gráfico, a própria lista, o cabeçalho, as colunas e o painel do lado ficam onde estavam;
só as linhas mudam, e o que não cabe rola dentro da lista. Vale para Plano de contas, Patrimônio, Evolução, Orçamento e
para toda lista em níveis que vier depois: tela nova com níveis entra no teste abaixo no mesmo PR.

- Colunas de largura fixa ou por peso, nunca pelo conteúdo das linhas (web: `table-layout: fixed`).
- A barra de rolagem não toma largura quando aparece: ou está sempre lá, ou não ocupa espaço.

| Teste | O que garante |
|---|---|
| `levels_layout_test.zig` | desktop: Plano de contas, Patrimônio, Evolução e Orçamento, numa janela baixa |
| `web.zig`: "leiaute: opening a level of a list…" | web: a grade e as colunas de Orçamento e Evolução |

## 5. Situação do lançamento e caixas de marcar

Padrão (pedido do dono, 29/12/2026): **a situação de um lançamento é sempre o selo com ícone**, nunca uma caixa de marcar
nem só a palavra. Vale para a gaveta, o Extrato e toda tela que vier a mostrá-la.

| Situação | Ícone (Font Awesome, sólido) | Tom |
|---|---|---|
| Realizado | `circle-check` | `positive` sobre `positive-tint` |
| Planejado | `clock` | `warning` sobre `warning-tint` |

- Só lendo: o selo; ícone de 12 px, 4 px antes da palavra. Nas linhas do Extrato só aparece o Planejado.
- Editando: as duas situações lado a lado, na altura de um campo; a escolhida no tom dela, a outra apagada. Passar de uma
  forma à outra não mexe no leiaute.
- Desktop: `screens/status.zig` (`badge`, `field`), sobre `badges.marked` e `badges.choice`. Web: `Screens.status` e
  `Screens.statusChoice`.
- Caixa de marcar é para ligar ou incluir algo (contas do Extrato, Considerar planejados, linhas da Importação): 18 px,
  marcada na cor `primary` com o ✓ (`check`) de 12 px em `on-primary`. Desktop: `buttons.checkbox`. Web:
  `input[type=checkbox]`.

| Teste | O que garante |
|---|---|
| `statement_screen_test.zig`: "Editar in the drawer…" | desktop: a escolha muda a situação; imagens `statement_edit` e `statement_planned` |
| `web.zig`, o teste da gaveta do Extrato | web: o selo lendo e a escolha editando |
